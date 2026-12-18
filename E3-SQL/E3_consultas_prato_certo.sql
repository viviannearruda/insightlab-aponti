-- =====================================================================
-- E3: Consultas e integração em SQL (DuckDB)
-- Projeto Prato Certo / GastroCore (desafio de Análise de Dados CESIC)
-- Base de 6 meses (2026-06-18 a 2026-12-14), dados sintéticos com sujeira proposital.
-- Execução: a partir da raiz do projeto, com os 8 CSVs originais em dados_brutos/
--           e a pasta dados_tratados/ criada para receber as exportações.
-- Camadas: Bronze (b_*, texto) > Silver (s_*, tipos e sinalizadores f_*) >
--          Quality Gate (qg_scorecard) > Gold (g_*, base_alvo, alvo).
-- Convenções: junções por id_filial, data e turno normalizado (nunca por nome).
--             NULO = dado ausente (não é zero). g/pax usa o pax SERVIDO.
--             Limiares (35 g/pax e 10% de desvio) comparados sem arredondar.
--             Nenhuma correção silenciosa: valores originais mantidos e linhas sinalizadas.
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Bronze: carga dos 8 CSVs como texto e conferência
-- ---------------------------------------------------------------------

CREATE OR REPLACE TABLE b_filiais AS
SELECT * FROM read_csv('dados_brutos/gastrocore_filiais_pe.csv', header=true, all_varchar=true);

CREATE OR REPLACE TABLE b_cmv AS
SELECT * FROM read_csv('dados_brutos/gastrocore_consumo_cmv.csv', header=true, all_varchar=true);

CREATE OR REPLACE TABLE b_desp AS
SELECT * FROM read_csv('dados_brutos/gastrocore_desperdicio_rdc216.csv', header=true, all_varchar=true);

CREATE OR REPLACE TABLE b_prot AS
SELECT * FROM read_csv('dados_brutos/gastrocore_processamento_proteinas.csv', header=true, all_varchar=true);

CREATE OR REPLACE TABLE b_compras AS
SELECT * FROM read_csv('dados_brutos/gastrocore_requisicoes_compras.csv', header=true, all_varchar=true);

CREATE OR REPLACE TABLE b_lotes AS
SELECT * FROM read_csv('dados_brutos/gastrocore_estoque_lotes.csv', header=true, all_varchar=true);

CREATE OR REPLACE TABLE b_card AS
SELECT * FROM read_csv('dados_brutos/gastrocore_cardapios_faturamento.csv', header=true, all_varchar=true);

CREATE OR REPLACE TABLE b_termo AS
SELECT * FROM read_csv('dados_brutos/gastrocore_termometria_rdc216.csv', header=true, all_varchar=true);

-- Linhas por tabela Bronze x total esperado pelo dicionário (gastrocore_schema.json 2.2.0)
-- A carga é feita com all_varchar: nada é convertido na Bronze, então formatos sujos (datas dd/mm/aaaa, espaços, caixa) não derrubam a leitura.
-- A conversão acontece na Silver com TRY_CAST.
-- O esperado vem do dicionário oficial.
WITH esperado(tabela, esperado) AS (VALUES
  ('b_filiais',5),('b_cmv',8644),('b_desp',4864),('b_prot',438),
  ('b_compras',438),('b_lotes',130),('b_card',2162),('b_termo',4143)),
obtido AS (
  SELECT 'b_filiais' AS tabela, COUNT(*) AS obtido FROM b_filiais
  UNION ALL SELECT 'b_cmv', COUNT(*) FROM b_cmv
  UNION ALL SELECT 'b_desp', COUNT(*) FROM b_desp
  UNION ALL SELECT 'b_prot', COUNT(*) FROM b_prot
  UNION ALL SELECT 'b_compras', COUNT(*) FROM b_compras
  UNION ALL SELECT 'b_lotes', COUNT(*) FROM b_lotes
  UNION ALL SELECT 'b_card', COUNT(*) FROM b_card
  UNION ALL SELECT 'b_termo', COUNT(*) FROM b_termo)
SELECT e.tabela, e.esperado, o.obtido, CASE WHEN e.esperado = o.obtido THEN 'OK' ELSE 'FALHA' END AS status
FROM esperado e JOIN obtido o USING (tabela)
ORDER BY e.tabela;

-- Período coberto por fonte (valores em texto: mínimo e máximo lexicográficos)
-- O cardápio tem datas em dois formatos (aaaa-mm-dd e dd/mm/aaaa), por isso o mínimo/máximo em texto engana.
-- Os intervalos corretos aparecem na Silver.
-- O estoque de lotes é uma fotografia do fim da janela, não uma série.
SELECT 'cmv' AS fonte, MIN(data_competencia) AS inicio, MAX(data_competencia) AS fim FROM b_cmv
UNION ALL SELECT 'desperdicio', MIN(data_registro), MAX(data_registro) FROM b_desp
UNION ALL SELECT 'termometria', MIN(data_registro), MAX(data_registro) FROM b_termo
UNION ALL SELECT 'proteinas', MIN(data_processamento), MAX(data_processamento) FROM b_prot
UNION ALL SELECT 'compras', MIN(data_solicitacao), MAX(data_solicitacao) FROM b_compras
UNION ALL SELECT 'cardapios (texto)', MIN(data_competencia), MAX(data_competencia) FROM b_card
UNION ALL SELECT 'estoque_lotes (recebimento)', MIN(data_recebimento), MAX(data_recebimento) FROM b_lotes;

-- ---------------------------------------------------------------------
-- 2. Silver: tipos, normalização e sinalizadores (nada é corrigido em silêncio)
-- ---------------------------------------------------------------------

-- Macro de normalização de turno
-- Remove espaços e padroniza a caixa.
-- O dicionário de normalização fica versionado aqui.
-- Valores finais: almoco, jantar, ceia.
CREATE OR REPLACE MACRO norm_turno(t) AS LOWER(TRIM(t));

-- Silver: filiais (cadastro oficial)
-- Tipologia oficial = segmento_uan (industrial, hospitalar, escolar).
-- A ponte com o ERP é codigo_erp_unidade.
-- recebe_hotbox indica as unidades abastecidas por Hot Box.
CREATE OR REPLACE VIEW s_filiais AS
SELECT TRY_CAST(id_filial AS INTEGER)               AS id_filial,
       codigo_unidade, TRIM(nome_unidade)            AS nome_unidade, cidade,
       tipo_operacao,
       TRY_CAST(capacidade_refeicoes_dia AS INTEGER) AS capacidade_refeicoes_dia,
       TRY_CAST(meta_cmv_percentual AS DOUBLE)       AS meta_cmv_pct,
       codigo_erp_unidade, segmento_uan,
       TRY_CAST(preco_contrato_pax_reais AS DOUBLE)  AS preco_contrato_pax,
       (recebe_transporte_hotbox = 'true')           AS recebe_hotbox
FROM b_filiais;

-- Silver: cardápios e faturamento
-- DISTINCT remove duplicatas exatas (mesmo id e mesmo conteúdo).
-- A data aceita os dois formatos e marca os casos fora do padrão.
-- erro_pax_pct = (servido - previsto) / previsto.
-- Os sinalizadores f_* apenas marcam: o valor original é mantido.
-- pax_atipico usa razão servido/previsto fora de 0,5 a 1,5 (premissa a validar com o CESIC).
CREATE OR REPLACE VIEW s_cardapio AS
WITH base AS (SELECT DISTINCT * FROM b_card)
SELECT TRY_CAST(id_cardapio AS INTEGER) AS id_cardapio,
       COALESCE(TRY_STRPTIME(data_competencia, '%Y-%m-%d'),
                TRY_STRPTIME(data_competencia, '%d/%m/%Y'))::DATE AS data,
       (data_competencia LIKE '%/%')                              AS f_data_fora_padrao,
       TRY_CAST(id_filial AS INTEGER) AS id_filial, codigo_erp_unidade, segmento_uan,
       norm_turno(turno) AS turno, prato_principal, guarnicao, salada, sobremesa,
       TRY_CAST(pax_previsto AS DOUBLE)                AS pax_previsto,
       TRY_CAST(pax_servido AS DOUBLE)                 AS pax_servido,
       TRY_CAST(preco_contrato_pax_reais AS DOUBLE)    AS preco_pax,
       TRY_CAST(faturamento_previsto_reais AS DOUBLE)  AS faturamento_previsto,
       TRY_CAST(faturamento_real_reais AS DOUBLE)      AS faturamento_real,
       TRY_CAST(custo_total_realizado_reais AS DOUBLE) AS custo_real,
       TRY_CAST(cmv_percentual AS DOUBLE)              AS cmv_pct_csv,
       TRY_CAST(margem_bruta_percentual AS DOUBLE)     AS margem_pct_csv,
       semaforo_cmv, semaforo_margem,
       (TRY_CAST(pax_servido AS DOUBLE) = 0)                                          AS f_pax_servido_zero,
       (TRY_CAST(pax_servido AS DOUBLE) / NULLIF(TRY_CAST(pax_previsto AS DOUBLE), 0) > 1.5
        OR TRY_CAST(pax_servido AS DOUBLE) / NULLIF(TRY_CAST(pax_previsto AS DOUBLE), 0) < 0.5) AS f_pax_atipico,
       (TRY_CAST(custo_total_realizado_reais AS DOUBLE) IS NULL
        OR TRY_CAST(custo_total_realizado_reais AS DOUBLE) <= 0)                      AS f_custo_invalido,
       (TRY_CAST(pax_servido AS DOUBLE) - TRY_CAST(pax_previsto AS DOUBLE))
         / NULLIF(TRY_CAST(pax_previsto AS DOUBLE), 0) * 100                          AS erro_pax_pct
FROM base;

-- Silver: consumo e CMV por linha de insumo (turno recuperado pelo faturamento)
-- Dois cuidados.
-- (1) Duplicatas exatas saem com DISTINCT.
-- (2) Algumas linhas trazem um rótulo de turno que contradiz o faturamento do turno: o faturamento_turno_reais identifica o turno do cardápio, então o turno é reatribuído por ele e a linha é marcada em f_turno_reatribuido (decisão registrada no Quality Gate).
-- O desvio % é recalculado sem arredondar.
-- Os valores em R$ são mantidos mesmo quando a quantidade ou o custo unitário estão inválidos.
CREATE OR REPLACE VIEW s_cmv AS
WITH base AS (SELECT DISTINCT * FROM b_cmv),
tipado AS (
  SELECT TRY_CAST(id_consumo AS INTEGER) AS id_consumo,
         TRY_CAST(data_competencia AS DATE) AS data,
         TRY_CAST(id_filial AS INTEGER) AS id_filial,
         TRIM(categoria_insumo) AS categoria_insumo, TRIM(nome_insumo) AS nome_insumo,
         norm_turno(turno) AS turno_csv,
         TRY_CAST(qtd_prevista_kg AS DOUBLE)        AS qtd_prevista_kg,
         TRY_CAST(qtd_real_kg AS DOUBLE)            AS qtd_real_kg,
         TRY_CAST(custo_unitario_kg AS DOUBLE)      AS custo_unitario_kg,
         TRY_CAST(cmv_orcado_reais AS DOUBLE)       AS cmv_orcado,
         TRY_CAST(cmv_realizado_reais AS DOUBLE)    AS cmv_realizado,
         TRY_CAST(desvio_cmv_reais AS DOUBLE)       AS desvio_reais,
         TRY_CAST(desvio_cmv_percentual AS DOUBLE)  AS desvio_pct_csv,
         REPLACE(UPPER(TRIM(classificacao_abc)), 'CURVA ', '') AS abc_csv,
         TRY_CAST(fator_correcao_teorico AS DOUBLE) AS fc_teorico,
         TRY_CAST(fator_correcao_real AS DOUBLE)    AS fc_real,
         motivo_desvio, codigo_erp_unidade,
         TRY_CAST(faturamento_turno_reais AS DOUBLE)    AS faturamento_turno,
         TRY_CAST(cmv_percentual_realizado AS DOUBLE)   AS cmv_pct_turno_csv,
         (turno NOT IN ('Almoco', 'Jantar', 'Ceia'))                          AS f_turno_fora_padrao
  FROM base
),
fat_unico AS (  -- faturamento real do cardápio que identifica um único turno no dia x filial
  SELECT data, id_filial, ROUND(faturamento_real, 2) AS fat, MIN(turno) AS turno_pelo_fat
  FROM s_cardapio GROUP BY data, id_filial, ROUND(faturamento_real, 2) HAVING COUNT(*) = 1
)
SELECT t.id_consumo, t.data, t.id_filial, t.categoria_insumo, t.nome_insumo,
       COALESCE(k.turno_pelo_fat, t.turno_csv) AS turno, t.turno_csv,
       (COALESCE(k.turno_pelo_fat, t.turno_csv) <> t.turno_csv) AS f_turno_reatribuido,
       t.qtd_prevista_kg, t.qtd_real_kg, t.custo_unitario_kg, t.cmv_orcado, t.cmv_realizado, t.desvio_reais,
       t.desvio_reais / NULLIF(t.cmv_orcado, 0) * 100 AS desvio_pct,
       t.desvio_pct_csv, t.abc_csv, t.fc_teorico, t.fc_real, t.fc_real / t.fc_teorico AS razao_fc,
       (1 - 1 / t.fc_teorico) * 100 AS perda_teorica_pct, (1 - 1 / t.fc_real) * 100 AS perda_real_pct,
       t.motivo_desvio, t.codigo_erp_unidade, t.faturamento_turno, t.cmv_pct_turno_csv,
       (t.qtd_real_kg <= 0)      AS f_qtd_real_invalida,
       (t.custo_unitario_kg = 0) AS f_custo_zero,
       (t.fc_real < 1)           AS f_fc_real_menor1
FROM tipado t
LEFT JOIN fat_unico k ON k.data = t.data AND k.id_filial = t.id_filial AND k.fat = ROUND(t.faturamento_turno, 2);

-- Silver: desperdício (balança RDC 216)
-- Tipo de descarte padronizado em resto_ingesta, sobra_limpa e pre_preparo.
-- Regras do negócio: o resto-ingesta não mede temperatura (NULO legítimo) e tem custo zero porque o insumo já foi contabilizado no CMV da refeição servida.
-- Faixa plausível para temperatura de alimento quente: 0 a 100 C (premissa).
-- Valores fora disso ficam em temp_bruta e viram NULO em temp_plausivel.
CREATE OR REPLACE VIEW s_desp AS
WITH base AS (SELECT DISTINCT * FROM b_desp)
SELECT TRY_CAST(id_registro AS INTEGER) AS id_registro,
       TRY_CAST(data_registro AS DATE) AS data,
       TRY_CAST(id_filial AS INTEGER) AS id_filial,
       norm_turno(turno) AS turno,
       CASE WHEN tipo_descarte LIKE 'Resto Ingesta%'  THEN 'resto_ingesta'
            WHEN tipo_descarte LIKE 'Sobra Limpa%'    THEN 'sobra_limpa'
            WHEN tipo_descarte LIKE 'Perda em Pre-Preparo%' THEN 'pre_preparo' END AS tipo,
       TRY_CAST(peso_kg AS DOUBLE)                      AS peso_kg,
       TRY_CAST(custo_estimado_reais AS DOUBLE)         AS custo_reais,
       TRY_CAST(refeicoes_produzidas_pax AS DOUBLE)     AS pax_produzido,
       TRY_CAST(refeicoes_servidas_pax AS DOUBLE)       AS pax_servido,
       TRY_CAST(resto_ingesta_por_pax_gramas AS DOUBLE) AS resto_g_pax_csv,
       TRY_CAST(temp_afericao_celsius AS DOUBLE)        AS temp_bruta,
       CASE WHEN TRY_CAST(temp_afericao_celsius AS DOUBLE) BETWEEN 0 AND 100
            THEN TRY_CAST(temp_afericao_celsius AS DOUBLE) END AS temp_plausivel,
       status_sanitario, motivo_declarado, nome_prato, causa_padronizada,
       (houve_transporte = 'true') AS houve_transporte,
       TRY_CAST(qtd_cubas_gn AS DOUBLE) AS qtd_cubas_gn, grupo_alimentar,
       (TRY_CAST(peso_kg AS DOUBLE) <= 0)                                   AS f_peso_nao_positivo,
       (TRY_CAST(refeicoes_servidas_pax AS DOUBLE) IS NULL
        OR TRY_CAST(refeicoes_servidas_pax AS DOUBLE) = 0)                  AS f_servido_ausente_ou_zero,
       (TRY_CAST(temp_afericao_celsius AS DOUBLE) IS NOT NULL
        AND NOT TRY_CAST(temp_afericao_celsius AS DOUBLE) BETWEEN 0 AND 100) AS f_temp_implausivel
FROM base;

-- Silver: termometria RDC 216
-- Premissa de plausibilidade: quente de 0 a 100 C e frio de -10 a 30 C.
-- O limite numérico sai do texto de limite_referencia (>= 60,0 C etc.).
-- A conformidade é recalculada na visão seguinte e comparada com a do arquivo.
CREATE OR REPLACE VIEW s_termo AS
WITH base AS (SELECT DISTINCT * FROM b_termo)
SELECT TRY_CAST(id_afericao AS INTEGER) AS id_afericao, TRY_CAST(data_registro AS DATE) AS data,
       hora_afericao, TRY_CAST(id_filial AS INTEGER) AS id_filial, norm_turno(turno) AS turno,
       equipamento, cadeia_termica, (houve_transporte = 'true') AS houve_transporte,
       TRY_CAST(tempo_rota_min AS DOUBLE)    AS tempo_rota_min,
       TRY_CAST(temperatura_celsius AS DOUBLE) AS temp_bruta,
       limite_referencia,
       TRY_CAST(REGEXP_EXTRACT(limite_referencia, '([0-9.]+)', 1) AS DOUBLE) AS limite_c,
       (conforme_rdc216 = 'true') AS conforme_csv, acao_corretiva,
       CASE WHEN cadeia_termica = 'quente' AND TRY_CAST(temperatura_celsius AS DOUBLE) BETWEEN 0 AND 100
            THEN TRY_CAST(temperatura_celsius AS DOUBLE)
            WHEN cadeia_termica = 'frio' AND TRY_CAST(temperatura_celsius AS DOUBLE) BETWEEN -10 AND 30
            THEN TRY_CAST(temperatura_celsius AS DOUBLE) END AS temp_plausivel
FROM base;

-- Silver: termometria com conformidade recalculada
-- Quente: temperatura >= limite (60 C no balcão e caldeirão, 65 C na expedição Hot Box).
-- Frio: temperatura <= limite (4 C proteínas, 5 C hortifrúti e laticínios).
-- Sem temperatura utilizável a conformidade fica NULA, não verdadeira nem falsa.
CREATE OR REPLACE VIEW s_termo2 AS
SELECT *,
       CASE WHEN temp_plausivel IS NULL THEN NULL
            WHEN cadeia_termica = 'quente' THEN temp_plausivel >= limite_c
            ELSE temp_plausivel <= limite_c END AS conforme_recalc,
       (tempo_rota_min > 40)  AS rota_acima_40min,
       (tempo_rota_min < 0)   AS f_rota_negativa,
       (temp_bruta IS NULL)   AS f_temp_nula,
       (temp_bruta IS NOT NULL AND temp_plausivel IS NULL) AS f_temp_implausivel
FROM s_termo;

-- Silver: processamento de proteínas
-- Regras do negócio: perda total = bruto - limpo (descongelamento + aparas + rejeito).
-- perda % = perda / bruto x 100.
-- FC = bruto / limpo e deve ser >= 1.
-- limite_perda_pct é meta normativa por produto.
-- f_medida_invalida marca apara negativa, perda negativa ou FC abaixo de 1.
CREATE OR REPLACE VIEW s_prot AS
SELECT TRY_CAST(data_processamento AS DATE) AS data, unidade_codigo,
       TRY_CAST(id_filial AS INTEGER) AS id_filial, norm_turno(turno) AS turno,
       tipo_proteina, TRIM(nome_proteina) AS nome_proteina,
       TRY_CAST(peso_bruto_kg AS DOUBLE)       AS peso_bruto_kg,
       TRY_CAST(peso_pos_descong_kg AS DOUBLE) AS peso_pos_descong_kg,
       TRY_CAST(apara_kg AS DOUBLE)            AS apara_kg,
       TRY_CAST(rejeito_kg AS DOUBLE)          AS rejeito_kg,
       TRY_CAST(peso_limpo_kg AS DOUBLE)       AS peso_limpo_kg,
       TRY_CAST(perda_total_kg AS DOUBLE)      AS perda_total_kg,
       TRY_CAST(perda_pct AS DOUBLE)           AS perda_pct,
       TRY_CAST(fator_correcao_real AS DOUBLE) AS fc_real,
       TRY_CAST(limite_perda_pct AS DOUBLE)    AS limite_perda_pct,
       status_perda, fornecedor, lote,
       (TRY_CAST(apara_kg AS DOUBLE) < 0 OR TRY_CAST(perda_total_kg AS DOUBLE) < 0
        OR TRY_CAST(fator_correcao_real AS DOUBLE) < 1) AS f_medida_invalida,
       (TRY_CAST(peso_bruto_kg AS DOUBLE) - TRY_CAST(peso_pos_descong_kg AS DOUBLE)) AS descongelamento_kg
FROM b_prot;

-- Silver: requisições D-1 e compras
-- UNI e UND são variantes de UN.
-- A conversão para kg ou litros depende de capacidade_embalagem_desc e não é aplicada: as comparações de atendimento são feitas em R$.
-- Requisição D-1 (RF-016): solicitado, entregue e pendente por item.
CREATE OR REPLACE VIEW s_compras AS
SELECT tipo_movimento, TRY_CAST(data_solicitacao AS DATE) AS data, unidade_codigo,
       TRY_CAST(id_filial AS INTEGER) AS id_filial, norm_turno(turno) AS turno,
       categoria_item, TRIM(nome_item) AS nome_item,
       CASE WHEN UPPER(TRIM(unidade_medida)) IN ('UNI', 'UND') THEN 'UN'
            ELSE UPPER(TRIM(unidade_medida)) END AS unidade_medida,
       unidade_medida AS unidade_medida_original,
       TRY_CAST(saldo_estoque AS DOUBLE)   AS saldo_estoque,
       TRY_CAST(qtd_solicitada AS DOUBLE)  AS qtd_solicitada,
       TRY_CAST(qtd_entregue AS DOUBLE)    AS qtd_entregue,
       TRY_CAST(qtd_pendente AS DOUBLE)    AS qtd_pendente,
       TRY_CAST(valor_unit_estimado AS DOUBLE)   AS valor_unit,
       TRY_CAST(valor_total_estimado AS DOUBLE)  AS valor_total,
       TRY_CAST(estoque_minimo AS DOUBLE)  AS estoque_minimo,
       lote, TRY_CAST(data_validade AS DATE) AS data_validade, capacidade_embalagem_desc,
       (TRY_CAST(qtd_entregue AS DOUBLE) > TRY_CAST(qtd_solicitada AS DOUBLE)) AS f_entregue_maior_que_solicitado
FROM b_compras;

-- Silver: estoque por lote (PVPS/FEFO)
-- O estoque é uma fotografia.
-- Os dias para vencer são recalculados contra a data de referência 2026-12-14 (fim da janela de dados, premissa explícita) e comparados com o valor do arquivo.
CREATE OR REPLACE VIEW s_lotes AS
SELECT id_lote, TRY_CAST(id_filial AS INTEGER) AS id_filial, categoria_item, TRIM(nome_item) AS nome_item,
       CASE WHEN UPPER(TRIM(unidade_medida)) IN ('UNI', 'UND') THEN 'UN'
            ELSE UPPER(TRIM(unidade_medida)) END AS unidade_medida,
       capacidade_embalagem_desc, lote, fornecedor,
       TRY_CAST(data_recebimento AS DATE) AS data_recebimento,
       TRY_CAST(data_validade AS DATE)    AS data_validade,
       TRY_CAST(dias_para_vencer AS INTEGER) AS dias_para_vencer_csv,
       (TRY_CAST(data_validade AS DATE) - DATE '2026-12-14') AS dias_para_vencer,
       TRY_CAST(saldo_lote AS DOUBLE)  AS saldo_lote,
       TRY_CAST(estoque_minimo AS DOUBLE) AS estoque_minimo,
       TRY_CAST(custo_unitario_reais AS DOUBLE)    AS custo_unitario,
       TRY_CAST(valor_total_lote_reais AS DOUBLE)  AS valor_lote_csv,
       status_estoque
FROM b_lotes;

-- ---------------------------------------------------------------------
-- 3. Quality Gate: regras com severidade, linhas afetadas e ação adotada
-- ---------------------------------------------------------------------

-- Quality Gate: scorecard por regra
-- Cada regra devolve linhas afetadas, total, severidade e ação adotada.
-- bloqueante = viola uma regra de negócio ou aritmética que invalida o campo; alerta = anomalia tratada por sinalização; informativo = ajuste de formato ou indicador.
-- Nenhuma correção é aplicada em silêncio: o valor original é mantido e a linha é sinalizada.
CREATE OR REPLACE TABLE qg_scorecard AS
SELECT 'CMV-01' AS regra, 'consumo_cmv' AS tabela, 'alerta' AS severidade, 'Linhas duplicadas por id_consumo' AS descricao, (SELECT COUNT(*) FROM b_cmv) - (SELECT COUNT(DISTINCT id_consumo) FROM b_cmv) AS linhas_afetadas, (SELECT COUNT(*) FROM b_cmv) AS linhas_total, 'Removidas (duplicata exata, DISTINCT)' AS acao_adotada
UNION ALL
SELECT 'CMV-02', 'consumo_cmv', 'informativo', 'Turno com espaço ou caixa fora do padrão', COUNT(*) FILTER (WHERE turno NOT IN ('Almoco','Jantar','Ceia')), COUNT(*), 'Normalizado (TRIM e LOWER)' FROM b_cmv
UNION ALL
SELECT 'CMV-03' AS regra, 'consumo_cmv' AS tabela, 'alerta' AS severidade, 'Turno do rótulo contradiz o faturamento do turno' AS descricao,
       COUNT(*) FILTER (WHERE f_turno_reatribuido) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Turno reatribuído pelo faturamento do cardápio; marcado em f_turno_reatribuido' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-04', 'consumo_cmv', 'informativo', 'Rótulo ABC fora do padrão Curva A/B/C', COUNT(*) FILTER (WHERE classificacao_abc NOT IN ('Curva A','Curva B','Curva C')), COUNT(*), 'Normalizado para A, B ou C' FROM b_cmv
UNION ALL
SELECT 'CMV-05' AS regra, 'consumo_cmv' AS tabela, 'bloqueante' AS severidade, 'Quantidade real <= 0 (negativa ou zero)' AS descricao,
       COUNT(*) FILTER (WHERE f_qtd_real_invalida) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Quantidade sinalizada; valores em R$ preservados para o CMV' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-06' AS regra, 'consumo_cmv' AS tabela, 'alerta' AS severidade, 'Custo unitário igual a zero' AS descricao,
       COUNT(*) FILTER (WHERE f_custo_zero) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; R$ preservado' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-07' AS regra, 'consumo_cmv' AS tabela, 'alerta' AS severidade, 'Fator de correção real < 1 (impossível)' AS descricao,
       COUNT(*) FILTER (WHERE f_fc_real_menor1) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; excluído das médias de FC' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-08' AS regra, 'consumo_cmv' AS tabela, 'alerta' AS severidade, 'Orçado difere de qtd prevista x custo unitário (tolerância 1%)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(qtd_prevista_kg * custo_unitario_kg / NULLIF(cmv_orcado, 0) - 1) > 0.01) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; usa-se o R$ do arquivo' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-09' AS regra, 'consumo_cmv' AS tabela, 'alerta' AS severidade, 'Realizado difere de qtd real x custo unitário (tolerância 1%)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(qtd_real_kg * custo_unitario_kg / NULLIF(cmv_realizado, 0) - 1) > 0.01 OR qtd_real_kg <= 0) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; usa-se o R$ do arquivo' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-10' AS regra, 'consumo_cmv' AS tabela, 'bloqueante' AS severidade, 'Desvio em R$ diferente de realizado - orçado (tolerância R$ 0,01)' AS descricao,
       COUNT(*) FILTER (WHERE ABS((cmv_realizado - cmv_orcado) - desvio_reais) > 0.01) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-11' AS regra, 'consumo_cmv' AS tabela, 'bloqueante' AS severidade, 'Desvio % do arquivo diferente do recalculado (tolerância 0,01 pp)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(desvio_pct - desvio_pct_csv) > 0.01) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-12' AS regra, 'consumo_cmv' AS tabela, 'informativo' AS severidade, 'Linha com desvio acima de 10% (gatilho de auditoria)' AS descricao,
       COUNT(*) FILTER (WHERE desvio_pct > 10) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Apenas indicador' AS acao_adotada
FROM s_cmv
UNION ALL
SELECT 'CMV-13', 'consumo_cmv', 'bloqueante', 'id_filial, nome ou código ERP divergente do cadastro', COUNT(*) FILTER (WHERE f.id_filial IS NULL), COUNT(*), 'Nenhuma (esperado 0)' FROM (SELECT DISTINCT TRY_CAST(id_filial AS INTEGER) AS id_filial, TRIM(nome_filial) AS nome, codigo_erp_unidade AS erp FROM b_cmv) c LEFT JOIN s_filiais f ON f.id_filial = c.id_filial AND f.nome_unidade = c.nome AND f.codigo_erp_unidade = c.erp
UNION ALL
SELECT 'CMV-14', 'consumo_cmv', 'alerta', 'Grupo dia x filial x turno com número de linhas diferente do padrão (4)', COUNT(*) FILTER (WHERE n <> 4), COUNT(*), 'Sinalizado' FROM (SELECT data, id_filial, turno, COUNT(*) AS n FROM s_cmv GROUP BY ALL)
UNION ALL
SELECT 'CAR-01', 'cardapios', 'alerta', 'Linhas duplicadas por id_cardapio', (SELECT COUNT(*) FROM b_card) - (SELECT COUNT(DISTINCT id_cardapio) FROM b_card), (SELECT COUNT(*) FROM b_card), 'Removidas (duplicata exata)'
UNION ALL
SELECT 'CAR-02' AS regra, 'cardapios' AS tabela, 'informativo' AS severidade, 'Data no formato dd/mm/aaaa' AS descricao,
       COUNT(*) FILTER (WHERE f_data_fora_padrao) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Convertida para DATE' AS acao_adotada
FROM s_cardapio
UNION ALL
SELECT 'CAR-03' AS regra, 'cardapios' AS tabela, 'bloqueante' AS severidade, 'Data fora da janela 2026-06-18 a 2026-12-14 ou inválida' AS descricao,
       COUNT(*) FILTER (WHERE data IS NULL OR data NOT BETWEEN DATE '2026-06-18' AND DATE '2026-12-14') AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_cardapio
UNION ALL
SELECT 'CAR-04' AS regra, 'cardapios' AS tabela, 'bloqueante' AS severidade, 'Pax servido igual a zero' AS descricao,
       COUNT(*) FILTER (WHERE f_pax_servido_zero) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; faturamento e g/pax ficam indeterminados' AS acao_adotada
FROM s_cardapio
UNION ALL
SELECT 'CAR-05' AS regra, 'cardapios' AS tabela, 'alerta' AS severidade, 'Pax servido atípico (razão ao previsto fora de 0,5 a 1,5)' AS descricao,
       COUNT(*) FILTER (WHERE f_pax_atipico AND NOT f_pax_servido_zero) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_cardapio
UNION ALL
SELECT 'CAR-06' AS regra, 'cardapios' AS tabela, 'bloqueante' AS severidade, 'Custo realizado nulo ou menor/igual a zero' AS descricao,
       COUNT(*) FILTER (WHERE f_custo_invalido) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; CMV % do cardápio indeterminado' AS acao_adotada
FROM s_cardapio
UNION ALL
SELECT 'CAR-07' AS regra, 'cardapios' AS tabela, 'alerta' AS severidade, 'Faturamento real diferente de pax servido x preço (tolerância R$ 0,05)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(pax_servido * preco_pax - faturamento_real) > 0.05) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_cardapio
UNION ALL
SELECT 'CAR-08' AS regra, 'cardapios' AS tabela, 'alerta' AS severidade, 'CMV % do arquivo diferente de custo / faturamento (tolerância 0,05 pp)' AS descricao,
       COUNT(*) FILTER (WHERE NOT f_custo_invalido AND ABS(custo_real / NULLIF(faturamento_real, 0) * 100 - cmv_pct_csv) > 0.05) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_cardapio
UNION ALL
SELECT 'CAR-09', 'cardapios', 'bloqueante', 'Chave dia x filial x turno duplicada no cardápio', COUNT(*) FILTER (WHERE n > 1), COUNT(*), 'Nenhuma (esperado 0)' FROM (SELECT data, id_filial, turno, COUNT(*) AS n FROM s_cardapio GROUP BY ALL)
UNION ALL
SELECT 'DES-01', 'desperdicio', 'alerta', 'Linhas duplicadas por id_registro', (SELECT COUNT(*) FROM b_desp) - (SELECT COUNT(DISTINCT id_registro) FROM b_desp), (SELECT COUNT(*) FROM b_desp), 'Removidas (duplicata exata)'
UNION ALL
SELECT 'DES-02', 'desperdicio', 'informativo', 'Turno ou nome da filial com espaço/caixa fora do padrão', COUNT(*) FILTER (WHERE turno NOT IN ('Almoco','Jantar','Ceia') OR nome_filial <> TRIM(nome_filial)), COUNT(*), 'Normalizado; a junção é por id_filial' FROM b_desp
UNION ALL
SELECT 'DES-03' AS regra, 'desperdicio' AS tabela, 'bloqueante' AS severidade, 'Peso menor ou igual a zero' AS descricao,
       COUNT(*) FILTER (WHERE f_peso_nao_positivo) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; resto do grupo fica indeterminado' AS acao_adotada
FROM s_desp
UNION ALL
SELECT 'DES-04' AS regra, 'desperdicio' AS tabela, 'alerta' AS severidade, 'Custo estimado nulo' AS descricao,
       COUNT(*) FILTER (WHERE custo_reais IS NULL) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; não imputado' AS acao_adotada
FROM s_desp
UNION ALL
SELECT 'DES-05' AS regra, 'desperdicio' AS tabela, 'bloqueante' AS severidade, 'Pax servido nulo ou zero' AS descricao,
       COUNT(*) FILTER (WHERE f_servido_ausente_ou_zero) AS linhas_afetadas, COUNT(*) AS linhas_total, 'g/pax do grupo fica indeterminado' AS acao_adotada
FROM s_desp
UNION ALL
SELECT 'DES-06' AS regra, 'desperdicio' AS tabela, 'bloqueante' AS severidade, 'Pax servido maior que pax produzido' AS descricao,
       COUNT(*) FILTER (WHERE pax_servido > pax_produzido) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_desp
UNION ALL
SELECT 'DES-07' AS regra, 'desperdicio' AS tabela, 'bloqueante' AS severidade, 'Resto-ingesta g/pax do arquivo diferente de peso/servido (tolerância 0,1 g)' AS descricao,
       COUNT(*) FILTER (WHERE tipo = 'resto_ingesta' AND ABS(peso_kg * 1000 / NULLIF(pax_servido, 0) - resto_g_pax_csv) > 0.1) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; usa-se o valor recalculado com o servido' AS acao_adotada
FROM s_desp
UNION ALL
SELECT 'DES-08' AS regra, 'desperdicio' AS tabela, 'alerta' AS severidade, 'Temperatura fora de 0 a 100 C (alimento quente)' AS descricao,
       COUNT(*) FILTER (WHERE f_temp_implausivel) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; temp_plausivel fica NULA' AS acao_adotada
FROM s_desp
UNION ALL
SELECT 'DES-09' AS regra, 'desperdicio' AS tabela, 'bloqueante' AS severidade, 'Temperatura preenchida no resto-ingesta (deveria ser nula)' AS descricao,
       COUNT(*) FILTER (WHERE tipo = 'resto_ingesta' AND temp_bruta IS NOT NULL) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_desp
UNION ALL
SELECT 'DES-10' AS regra, 'desperdicio' AS tabela, 'bloqueante' AS severidade, 'Custo do resto-ingesta diferente de zero (regra contábil: zero)' AS descricao,
       COUNT(*) FILTER (WHERE tipo = 'resto_ingesta' AND custo_reais <> 0) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_desp
UNION ALL
SELECT 'DES-11', 'desperdicio', 'alerta', 'Grupo dia x filial x turno com número de registros de resto-ingesta diferente de 1', COUNT(*) FILTER (WHERE n_resto <> 1), COUNT(*), 'Resto do grupo fica indeterminado (ausência não é zero)' FROM (SELECT data, id_filial, turno, COUNT(*) FILTER (WHERE tipo = 'resto_ingesta') AS n_resto FROM s_desp GROUP BY ALL)
UNION ALL
SELECT 'DES-12', 'desperdicio', 'alerta', 'Pax servido do desperdício diferente do pax servido do cardápio', COUNT(*) FILTER (WHERE d.pax_servido <> c.pax_servido), COUNT(*), 'Sinalizado; o servido do desperdício é o oficial para g/pax' FROM s_desp d JOIN s_cardapio c ON c.data = d.data AND c.id_filial = d.id_filial AND c.turno = d.turno WHERE d.tipo = 'resto_ingesta'
UNION ALL
SELECT 'TER-01', 'termometria', 'alerta', 'Linhas duplicadas por id_afericao', (SELECT COUNT(*) FROM b_termo) - (SELECT COUNT(DISTINCT id_afericao) FROM b_termo), (SELECT COUNT(*) FROM b_termo), 'Removidas (duplicata exata)'
UNION ALL
SELECT 'TER-02' AS regra, 'termometria' AS tabela, 'alerta' AS severidade, 'Temperatura nula' AS descricao,
       COUNT(*) FILTER (WHERE f_temp_nula) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; conformidade indeterminada' AS acao_adotada
FROM s_termo2
UNION ALL
SELECT 'TER-03' AS regra, 'termometria' AS tabela, 'alerta' AS severidade, 'Temperatura implausível (fora da faixa da cadeia)' AS descricao,
       COUNT(*) FILTER (WHERE f_temp_implausivel) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; conformidade indeterminada' AS acao_adotada
FROM s_termo2
UNION ALL
SELECT 'TER-04' AS regra, 'termometria' AS tabela, 'alerta' AS severidade, 'Tempo de rota negativo' AS descricao,
       COUNT(*) FILTER (WHERE f_rota_negativa) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_termo2
UNION ALL
SELECT 'TER-05' AS regra, 'termometria' AS tabela, 'alerta' AS severidade, 'Conformidade do arquivo diferente da recalculada pela faixa RDC 216' AS descricao,
       COUNT(*) FILTER (WHERE conforme_recalc IS NOT NULL AND conforme_recalc <> conforme_csv) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; usa-se a recalculada' AS acao_adotada
FROM s_termo2
UNION ALL
SELECT 'TER-06' AS regra, 'termometria' AS tabela, 'alerta' AS severidade, 'Não conforme (arquivo) sem ação corretiva' AS descricao,
       COUNT(*) FILTER (WHERE NOT conforme_csv AND acao_corretiva = 'Nenhuma') AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_termo2
UNION ALL
SELECT 'TER-07' AS regra, 'termometria' AS tabela, 'informativo' AS severidade, 'Rota acima de 40 min (referência do roteiro)' AS descricao,
       COUNT(*) FILTER (WHERE equipamento LIKE 'Expedicao%' AND rota_acima_40min) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Apenas indicador' AS acao_adotada
FROM s_termo2
UNION ALL
SELECT 'TER-08', 'termometria', 'bloqueante', 'houve_transporte diferente do cadastro (recebe_hotbox) na expedição', COUNT(*) FILTER (WHERE t.houve_transporte <> f.recebe_hotbox), COUNT(*), 'Nenhuma (esperado 0)' FROM s_termo2 t JOIN s_filiais f USING (id_filial) WHERE t.equipamento LIKE 'Expedicao%'
UNION ALL
SELECT 'PRO-01' AS regra, 'proteinas' AS tabela, 'alerta' AS severidade, 'Apara, perda negativa ou FC < 1' AS descricao,
       COUNT(*) FILTER (WHERE f_medida_invalida) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; excluído das médias' AS acao_adotada
FROM s_prot
UNION ALL
SELECT 'PRO-02' AS regra, 'proteinas' AS tabela, 'bloqueante' AS severidade, 'Perda total diferente de bruto - limpo (tolerância 0,02 kg)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(peso_bruto_kg - peso_limpo_kg - perda_total_kg) > 0.02) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_prot
UNION ALL
SELECT 'PRO-03' AS regra, 'proteinas' AS tabela, 'alerta' AS severidade, 'Peso limpo diferente de pós-descongelamento - apara - rejeito' AS descricao,
       COUNT(*) FILTER (WHERE ABS(peso_pos_descong_kg - apara_kg - rejeito_kg - peso_limpo_kg) > 0.02) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_prot
UNION ALL
SELECT 'PRO-04' AS regra, 'proteinas' AS tabela, 'bloqueante' AS severidade, 'FC diferente de bruto / limpo (tolerância 0,01)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(peso_bruto_kg / NULLIF(peso_limpo_kg, 0) - fc_real) > 0.01) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_prot
UNION ALL
SELECT 'PRO-05' AS regra, 'proteinas' AS tabela, 'alerta' AS severidade, 'Status incoerente com o limite (acima do limite com status dentro da meta e vice-versa)' AS descricao,
       COUNT(*) FILTER (WHERE (perda_pct > limite_perda_pct AND status_perda = 'DENTRO_DA_META') OR (perda_pct <= limite_perda_pct AND status_perda = 'ACIMA_DO_LIMITE')) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_prot
UNION ALL
SELECT 'PRO-06' AS regra, 'proteinas' AS tabela, 'alerta' AS severidade, 'Fornecedor ou lote não preenchido' AS descricao,
       COUNT(*) FILTER (WHERE fornecedor IS NULL OR TRIM(fornecedor) = '' OR lote IS NULL OR TRIM(lote) = '') AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_prot
UNION ALL
SELECT 'COM-01' AS regra, 'compras' AS tabela, 'bloqueante' AS severidade, 'Pendente diferente de solicitado - entregue (tolerância 0,05)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(qtd_solicitada - qtd_entregue - qtd_pendente) > 0.05) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_compras
UNION ALL
SELECT 'COM-02' AS regra, 'compras' AS tabela, 'alerta' AS severidade, 'Entregue maior que solicitado (pendente negativo)' AS descricao,
       COUNT(*) FILTER (WHERE f_entregue_maior_que_solicitado) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_compras
UNION ALL
SELECT 'COM-03' AS regra, 'compras' AS tabela, 'bloqueante' AS severidade, 'Valor total diferente de qtd solicitada x valor unitário (tolerância R$ 0,05)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(qtd_solicitada * valor_unit - valor_total) > 0.05) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Nenhuma (esperado 0)' AS acao_adotada
FROM s_compras
UNION ALL
SELECT 'COM-04' AS regra, 'compras' AS tabela, 'informativo' AS severidade, 'Unidade de medida fora do padrão (UNI, UND, caixa baixa, espaço)' AS descricao,
       COUNT(*) FILTER (WHERE unidade_medida_original NOT IN ('KG','UN','GL')) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Normalizada (UNI e UND viram UN)' AS acao_adotada
FROM s_compras
UNION ALL
SELECT 'COM-05' AS regra, 'compras' AS tabela, 'alerta' AS severidade, 'Data de validade nula' AS descricao,
       COUNT(*) FILTER (WHERE data_validade IS NULL) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado; não imputado' AS acao_adotada
FROM s_compras
UNION ALL
SELECT 'COM-06' AS regra, 'compras' AS tabela, 'alerta' AS severidade, 'Validade anterior à data da solicitação (lote vencido)' AS descricao,
       COUNT(*) FILTER (WHERE data_validade < data) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_compras
UNION ALL
SELECT 'EST-01' AS regra, 'estoque_lotes' AS tabela, 'bloqueante' AS severidade, 'Saldo do lote negativo' AS descricao,
       COUNT(*) FILTER (WHERE saldo_lote < 0) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_lotes
UNION ALL
SELECT 'EST-02' AS regra, 'estoque_lotes' AS tabela, 'alerta' AS severidade, 'Dias para vencer do arquivo diferente do recalculado (ref. 2026-12-14)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(dias_para_vencer - dias_para_vencer_csv) > 1) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Usa-se o recalculado' AS acao_adotada
FROM s_lotes
UNION ALL
SELECT 'EST-03' AS regra, 'estoque_lotes' AS tabela, 'alerta' AS severidade, 'Status incoerente com a validade (vencido com validade futura ou o contrário)' AS descricao,
       COUNT(*) FILTER (WHERE (status_estoque = 'vencido' AND dias_para_vencer >= 0) OR (status_estoque <> 'vencido' AND dias_para_vencer < 0)) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_lotes
UNION ALL
SELECT 'EST-04' AS regra, 'estoque_lotes' AS tabela, 'alerta' AS severidade, 'Valor do lote diferente de saldo x custo unitário (tolerância R$ 0,05)' AS descricao,
       COUNT(*) FILTER (WHERE ABS(saldo_lote * custo_unitario - valor_lote_csv) > 0.05) AS linhas_afetadas, COUNT(*) AS linhas_total, 'Sinalizado' AS acao_adotada
FROM s_lotes
UNION ALL
SELECT 'FIL-01', 'filiais', 'bloqueante', 'Mapeamento filial para ERP, segmento, preço e Hot Box diferente do oficial', COUNT(*) FILTER (WHERE NOT ok), COUNT(*), 'Nenhuma (esperado 0)' FROM (SELECT f.id_filial, (m.erp = f.codigo_erp_unidade AND m.seg = f.segmento_uan AND m.preco = f.preco_contrato_pax AND m.hot = f.recebe_hotbox) AS ok FROM s_filiais f JOIN (VALUES (1,'IND-01','industrial',14.5,FALSE),(2,'IND-01','industrial',14.5,TRUE),(3,'ESC-03','escolar',12.8,FALSE),(4,'HOSP-02','hospitalar',18.9,FALSE),(5,'IND-01','industrial',14.5,TRUE)) m(id, erp, seg, preco, hot) ON m.id = f.id_filial);

-- Quality Gate: resumo por tabela e severidade
SELECT tabela, severidade, COUNT(*) AS regras,
       SUM(CASE WHEN linhas_afetadas > 0 THEN 1 ELSE 0 END) AS regras_disparadas,
       SUM(linhas_afetadas) AS linhas_afetadas
FROM qg_scorecard
GROUP BY tabela, severidade
ORDER BY tabela, severidade;

-- Exportação: scorecard do Quality Gate
-- Alimenta a aba Problemas de qualidade do Excel (E2) e o log de decisões do Python (E4).
COPY (
SELECT * FROM qg_scorecard ORDER BY regra
) TO 'dados_tratados/E3_quality_gate_scorecard.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 4. CMV por turno: real x teórico, desvio e faixas de CMV %
-- ---------------------------------------------------------------------

-- Gold: CMV por dia x filial x turno (desvio calculado sem arredondar)
-- O desvio do turno é a soma do realizado menos a soma do orçado, dividida pelo orçado (ponderado pelo valor, não a média dos percentuais das linhas).
-- Esse desvio % é comparado sem arredondar com o gatilho de auditoria de 10%.
-- cmv_insumos_pct_fat usa apenas os 4 insumos do arquivo de consumo e NÃO é o CMV % oficial do turno, que vem do cardápio (custo total realizado / faturamento).
CREATE OR REPLACE VIEW g_cmv_turno AS
SELECT data, id_filial, turno,
       COUNT(*)                                   AS linhas_insumo,
       SUM(cmv_orcado)                            AS cmv_orcado,
       SUM(cmv_realizado)                         AS cmv_realizado,
       SUM(desvio_reais)                          AS desvio_reais,
       SUM(desvio_reais) / NULLIF(SUM(cmv_orcado), 0) * 100 AS desvio_pct,
       MAX(faturamento_turno)                     AS faturamento_turno,
       SUM(cmv_realizado) / NULLIF(MAX(faturamento_turno), 0) * 100 AS cmv_insumos_pct_fat
FROM s_cmv
GROUP BY data, id_filial, turno;

-- Resumo geral do CMV (insumos)
SELECT COUNT(*) AS linhas, ROUND(SUM(cmv_orcado), 2) AS cmv_orcado, ROUND(SUM(cmv_realizado), 2) AS cmv_realizado,
       ROUND(SUM(desvio_reais), 2) AS desvio_reais,
       ROUND(SUM(desvio_reais) / SUM(cmv_orcado) * 100, 2) AS desvio_pct,
       SUM(CASE WHEN desvio_pct > 10 THEN 1 ELSE 0 END) AS linhas_acima_10pct
FROM s_cmv;

-- CMV % oficial por filial e faixa de CMV (cardápio: custo realizado / faturamento)
-- CMV % = custo total de insumos / faturamento bruto x 100.
-- Faixas oficiais: até 32,0 saudável, 32,1 a 36,0 atenção, acima de 36,0 crítico.
-- A meta contratual por filial (meta_cmv_pct) é comparada à parte.
-- Turnos com custo inválido ou pax servido zero ficam fora (indeterminados), não entram como zero.
WITH k AS (
  SELECT c.*, f.nome_unidade AS filial, f.meta_cmv_pct,
         CASE WHEN f_custo_invalido OR f_pax_servido_zero THEN NULL
              ELSE custo_real / NULLIF(faturamento_real, 0) * 100 END AS cmv_pct
  FROM s_cardapio c JOIN s_filiais f USING (id_filial)
)
SELECT filial, segmento_uan, COUNT(*) AS turnos, COUNT(cmv_pct) AS turnos_com_cmv,
       ROUND(SUM(custo_real) FILTER (WHERE cmv_pct IS NOT NULL) / SUM(faturamento_real) FILTER (WHERE cmv_pct IS NOT NULL) * 100, 2) AS cmv_pct_ponderado,
       ANY_VALUE(meta_cmv_pct) AS meta_cmv_pct,
       SUM(CASE WHEN cmv_pct <= 32 THEN 1 ELSE 0 END) AS saudavel_ate_32,
       SUM(CASE WHEN cmv_pct > 32 AND cmv_pct <= 36 THEN 1 ELSE 0 END) AS atencao_32_a_36,
       SUM(CASE WHEN cmv_pct > 36 THEN 1 ELSE 0 END) AS critico_acima_36
FROM k GROUP BY filial, segmento_uan ORDER BY filial;

-- Margem bruta % e semáforo por segmento (regra dos 3 segundos: > 55 verde, 30 a 55 âmbar, < 30 vermelho)
-- Duas réguas aparecem lado a lado porque o roteiro do professor cita margem > 25% e o dicionário do ERP traz o semáforo 55/30.
-- Qual vale como meta é uma decisão em aberto com o CESIC.
WITH k AS (
  SELECT segmento_uan, faturamento_real, custo_real,
         CASE WHEN f_custo_invalido OR f_pax_servido_zero THEN NULL
              ELSE (faturamento_real - custo_real) / NULLIF(faturamento_real, 0) * 100 END AS margem_pct
  FROM s_cardapio)
SELECT segmento_uan, COUNT(*) AS turnos, COUNT(margem_pct) AS com_margem,
       ROUND(AVG(margem_pct), 2) AS margem_media_pct,
       SUM(CASE WHEN margem_pct > 55 THEN 1 ELSE 0 END) AS verde,
       SUM(CASE WHEN margem_pct BETWEEN 30 AND 55 THEN 1 ELSE 0 END) AS ambar,
       SUM(CASE WHEN margem_pct < 30 THEN 1 ELSE 0 END) AS vermelho,
       SUM(CASE WHEN margem_pct > 25 THEN 1 ELSE 0 END) AS acima_25_roteiro
FROM k GROUP BY segmento_uan ORDER BY segmento_uan;

-- CMV por filial (insumos): orçado, desvio em R$ e participação no desvio
SELECT f.nome_unidade AS filial, COUNT(*) AS linhas,
       ROUND(SUM(c.cmv_orcado), 2) AS cmv_orcado,
       ROUND(SUM(c.desvio_reais), 2) AS desvio_reais,
       ROUND(SUM(c.desvio_reais) / SUM(c.cmv_orcado) * 100, 2) AS desvio_pct,
       ROUND(SUM(c.desvio_reais) * 100.0 / SUM(SUM(c.desvio_reais)) OVER (), 1) AS pct_do_desvio
FROM s_cmv c JOIN s_filiais f USING (id_filial)
GROUP BY f.nome_unidade ORDER BY desvio_reais DESC;

-- Perda em R$ por categoria de insumo
-- razao_fc = FC real / FC teórico (acima de 1 indica perda maior que a ficha técnica).
-- excesso_perda_pp = perda real - perda teórica em pontos percentuais.
-- Linhas com FC real menor que 1 ficam fora das médias de FC.
COPY (
SELECT categoria_insumo, COUNT(*) AS linhas,
       ROUND(SUM(cmv_orcado), 2) AS cmv_orcado, ROUND(SUM(desvio_reais), 2) AS desvio_reais,
       ROUND(SUM(desvio_reais) / SUM(cmv_orcado) * 100, 2) AS desvio_pct,
       ROUND(SUM(desvio_reais) * 100.0 / SUM(SUM(desvio_reais)) OVER (), 1) AS pct_do_desvio,
       ROUND(AVG(razao_fc) FILTER (WHERE NOT f_fc_real_menor1), 3) AS razao_fc_media,
       ROUND(AVG(perda_real_pct - perda_teorica_pct) FILTER (WHERE NOT f_fc_real_menor1), 2) AS excesso_perda_pp
FROM s_cmv GROUP BY categoria_insumo ORDER BY desvio_reais DESC
) TO 'dados_tratados/E3_cmv_por_categoria.csv' (HEADER, DELIMITER ',');

-- Curva ABC por insumo (80/95): desvio e consumo
-- Classe A até 80% do acumulado, B até 95%, C acima; o insumo que cruza o limite entra na classe.
-- A classe é calculada sobre o desvio (hipótese H2 de Pareto) e sobre o consumo.
-- Com apenas 12 insumos a curva é grosseira.
-- O rótulo ABC do arquivo é por linha (varia dentro do mesmo insumo), por isso se mostra o mais frequente apenas como referência.
COPY (
WITH por_insumo AS (
  SELECT nome_insumo, ANY_VALUE(categoria_insumo) AS categoria_insumo, COUNT(*) AS linhas,
         SUM(cmv_realizado) AS cmv_realizado, SUM(desvio_reais) AS desvio_reais,
         MODE(abc_csv) AS rotulo_abc_csv_mais_frequente
  FROM s_cmv GROUP BY nome_insumo),
acum AS (
  SELECT *,
         SUM(desvio_reais)  OVER (ORDER BY desvio_reais DESC, nome_insumo)  AS desvio_acum,
         SUM(desvio_reais)  OVER ()                                          AS desvio_total,
         SUM(cmv_realizado) OVER (ORDER BY cmv_realizado DESC, nome_insumo) AS consumo_acum,
         SUM(cmv_realizado) OVER ()                                          AS consumo_total
  FROM por_insumo)
SELECT nome_insumo, categoria_insumo, linhas,
       ROUND(cmv_realizado, 2) AS cmv_realizado, ROUND(desvio_reais, 2) AS desvio_reais,
       ROUND(desvio_reais * 100.0 / desvio_total, 1) AS pct_desvio,
       ROUND(desvio_acum * 100.0 / desvio_total, 1)  AS pct_desvio_acumulado,
       CASE WHEN (desvio_acum - desvio_reais) / desvio_total < 0.80 THEN 'A'
            WHEN (desvio_acum - desvio_reais) / desvio_total < 0.95 THEN 'B' ELSE 'C' END AS classe_abc_desvio,
       CASE WHEN (consumo_acum - cmv_realizado) / consumo_total < 0.80 THEN 'A'
            WHEN (consumo_acum - cmv_realizado) / consumo_total < 0.95 THEN 'B' ELSE 'C' END AS classe_abc_consumo,
       rotulo_abc_csv_mais_frequente
FROM acum ORDER BY desvio_reais DESC
) TO 'dados_tratados/E3_cmv_por_insumo_abc.csv' (HEADER, DELIMITER ',');

-- Rótulo ABC do arquivo x classe calculada sobre o consumo (por linha)
-- Mede o quanto o rótulo ABC gravado no arquivo discorda da classificação recalculada pelo consumo acumulado.
WITH por_insumo AS (SELECT nome_insumo, SUM(cmv_realizado) AS cmv FROM s_cmv GROUP BY nome_insumo),
acum AS (SELECT *, SUM(cmv) OVER (ORDER BY cmv DESC, nome_insumo) AS ac, SUM(cmv) OVER () AS tot FROM por_insumo),
cls AS (SELECT nome_insumo, CASE WHEN (ac - cmv) / tot < 0.80 THEN 'A' WHEN (ac - cmv) / tot < 0.95 THEN 'B' ELSE 'C' END AS classe FROM acum)
SELECT COUNT(*) AS linhas, SUM(CASE WHEN s.abc_csv <> c.classe THEN 1 ELSE 0 END) AS rotulo_diverge_do_calculado,
       ROUND(100.0 * SUM(CASE WHEN s.abc_csv <> c.classe THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_diverge
FROM s_cmv s JOIN cls c USING (nome_insumo);

-- Exportação: CMV por linha (Silver com sinalizadores)
COPY (
SELECT s.*, f.nome_unidade AS filial FROM s_cmv s JOIN s_filiais f USING (id_filial) ORDER BY data, id_filial, turno, nome_insumo
) TO 'dados_tratados/E3_cmv_linha.csv' (HEADER, DELIMITER ',');

-- Exportação: CMV por dia x filial x turno
COPY (
SELECT * FROM g_cmv_turno ORDER BY data, id_filial, turno
) TO 'dados_tratados/E3_cmv_dia_filial_turno.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 5. Desperdício: kg, R$ e resto-ingesta por comensal servido
-- ---------------------------------------------------------------------

-- Conferência: g/pax recomposto com o servido x valor do arquivo
-- Confirma qual denominador o arquivo usa.
-- O esperado é que a coluna bate_com_servido cubra quase todos os registros e bate_com_produzido quase nenhum, o que valida a regra de dividir pelo servido.
SELECT COUNT(*) AS registros_resto,
       SUM(CASE WHEN ABS(peso_kg * 1000 / NULLIF(pax_servido, 0) - resto_g_pax_csv) <= 0.1 THEN 1 ELSE 0 END) AS bate_com_servido,
       SUM(CASE WHEN ABS(peso_kg * 1000 / NULLIF(pax_produzido, 0) - resto_g_pax_csv) <= 0.1 THEN 1 ELSE 0 END) AS bate_com_produzido,
       SUM(CASE WHEN pax_servido IS NULL OR pax_servido = 0 THEN 1 ELSE 0 END) AS sem_servido_utilizavel
FROM s_desp WHERE tipo = 'resto_ingesta';

-- Desperdício por tipo de descarte (kg e R$)
-- O custo do resto-ingesta é zero por regra contábil (o insumo já está no CMV da refeição servida), portanto o R$ de desperdício evitável está na sobra limpa e no pré-preparo.
-- Não se imputa custo ao resto-ingesta.
SELECT tipo, COUNT(*) AS registros, ROUND(SUM(peso_kg) FILTER (WHERE NOT f_peso_nao_positivo), 1) AS kg,
       ROUND(SUM(custo_reais), 2) AS reais,
       ROUND(SUM(custo_reais) * 100.0 / SUM(SUM(custo_reais)) OVER (), 1) AS pct_do_valor
FROM s_desp GROUP BY tipo ORDER BY reais DESC;

-- Gold: desperdício por dia x filial x turno
-- O resto-ingesta só é calculado quando o grupo tem exatamente 1 registro com peso positivo e servido válido.
-- Com 0 ou 2 registros (provável rótulo de turno trocado) o resto fica NULO: ausência de pesagem não é zero.
-- O g/pax usa o pax servido e não é arredondado.
-- O R$ evitável soma sobra limpa e pré-preparo.
CREATE OR REPLACE VIEW g_desp_turno AS
WITH g AS (
  SELECT data, id_filial, turno,
         COUNT(*) FILTER (WHERE tipo = 'resto_ingesta') AS n_resto,
         SUM(peso_kg) FILTER (WHERE tipo = 'resto_ingesta' AND NOT f_peso_nao_positivo) AS resto_kg_bruto,
         MAX(pax_servido) FILTER (WHERE tipo = 'resto_ingesta' AND NOT f_servido_ausente_ou_zero) AS pax_servido,
         MAX(pax_produzido) FILTER (WHERE tipo = 'resto_ingesta') AS pax_produzido,
         SUM(peso_kg) FILTER (WHERE tipo = 'sobra_limpa' AND NOT f_peso_nao_positivo) AS sobra_limpa_kg,
         SUM(custo_reais) FILTER (WHERE tipo = 'sobra_limpa') AS sobra_limpa_reais,
         SUM(peso_kg) FILTER (WHERE tipo = 'pre_preparo' AND NOT f_peso_nao_positivo) AS pre_preparo_kg,
         SUM(custo_reais) FILTER (WHERE tipo = 'pre_preparo') AS pre_preparo_reais,
         SUM(qtd_cubas_gn) FILTER (WHERE tipo = 'sobra_limpa') AS cubas_gn_sobra,
         BOOL_OR(houve_transporte) AS houve_transporte
  FROM s_desp GROUP BY data, id_filial, turno)
SELECT data, id_filial, turno, n_resto,
       CASE WHEN n_resto = 1 THEN resto_kg_bruto END AS resto_kg,
       pax_servido, pax_produzido,
       CASE WHEN n_resto = 1 THEN resto_kg_bruto * 1000 / NULLIF(pax_servido, 0) END AS resto_g_pax,
       sobra_limpa_kg, sobra_limpa_reais, pre_preparo_kg, pre_preparo_reais, cubas_gn_sobra, houve_transporte,
       sobra_limpa_kg * 1000 / NULLIF(pax_servido, 0) AS sobra_limpa_g_pax,
       COALESCE(sobra_limpa_reais, 0) + COALESCE(pre_preparo_reais, 0) AS desperdicio_reais_evitavel
FROM g;

-- Resto-ingesta (g/pax) por filial e segmento
-- Meta: até 35 g por comensal servido.
-- Média simples (por turno) e ponderada (kg total / pax total) lado a lado.
SELECT f.nome_unidade AS filial, f.segmento_uan, COUNT(*) AS turnos, COUNT(g.resto_g_pax) AS turnos_com_resto,
       ROUND(AVG(g.resto_g_pax), 1) AS resto_g_pax_medio,
       ROUND(SUM(g.resto_kg) * 1000 / SUM(g.pax_servido) FILTER (WHERE g.resto_g_pax IS NOT NULL), 1) AS resto_g_pax_ponderado,
       SUM(CASE WHEN g.resto_g_pax > 35 THEN 1 ELSE 0 END) AS turnos_acima_35g,
       ROUND(100.0 * SUM(CASE WHEN g.resto_g_pax > 35 THEN 1 ELSE 0 END) / NULLIF(COUNT(g.resto_g_pax), 0), 1) AS pct_acima_35g
FROM g_desp_turno g JOIN s_filiais f USING (id_filial)
GROUP BY f.nome_unidade, f.segmento_uan ORDER BY resto_g_pax_medio DESC;

-- Resto-ingesta (g/pax) por turno (hipótese H1: ceia x almoço)
-- Compara os turnos pela média, pela mediana e pela fração acima de 35 g.
-- É uma associação descritiva, não prova causa.
SELECT turno, COUNT(*) AS turnos, COUNT(resto_g_pax) AS com_resto,
       ROUND(AVG(resto_g_pax), 1) AS resto_g_pax_medio,
       ROUND(QUANTILE_CONT(resto_g_pax, 0.5), 1) AS mediana,
       SUM(CASE WHEN resto_g_pax > 35 THEN 1 ELSE 0 END) AS acima_35g,
       ROUND(100.0 * SUM(CASE WHEN resto_g_pax > 35 THEN 1 ELSE 0 END) / NULLIF(COUNT(resto_g_pax), 0), 1) AS pct_acima_35g
FROM g_desp_turno GROUP BY turno ORDER BY resto_g_pax_medio DESC;

-- Preparações e grupos com maior sobra limpa
-- Ranking das preparações por R$ de sobra limpa (custo evitável).
-- A coluna sobra_g_pax divide pelo servido.
-- Cubas GN vêm do Modo Cubas da balança.
COPY (
SELECT d.nome_prato, d.grupo_alimentar, COUNT(*) AS registros,
       ROUND(SUM(d.peso_kg) FILTER (WHERE NOT d.f_peso_nao_positivo), 1) AS sobra_kg,
       ROUND(SUM(d.custo_reais), 2) AS sobra_reais,
       ROUND(AVG(d.qtd_cubas_gn), 2) AS cubas_gn_media,
       ROUND(SUM(d.peso_kg) FILTER (WHERE NOT d.f_peso_nao_positivo) * 1000.0
             / SUM(d.pax_servido) FILTER (WHERE NOT d.f_servido_ausente_ou_zero), 1) AS sobra_g_pax
FROM s_desp d WHERE d.tipo = 'sobra_limpa'
GROUP BY d.nome_prato, d.grupo_alimentar ORDER BY sobra_reais DESC
) TO 'dados_tratados/E3_sobra_limpa_por_prato.csv' (HEADER, DELIMITER ',');

-- Sobra limpa por causa padronizada e transporte
-- Substitui o ranking por motivo livre da versão anterior: agora existe causa padronizada.
-- A temperatura média usa só valores plausíveis.
COPY (
SELECT causa_padronizada, houve_transporte, COUNT(*) AS registros,
       ROUND(SUM(peso_kg) FILTER (WHERE NOT f_peso_nao_positivo), 1) AS kg,
       ROUND(SUM(custo_reais), 2) AS reais,
       ROUND(AVG(temp_plausivel), 1) AS temp_media_plausivel
FROM s_desp WHERE tipo = 'sobra_limpa'
GROUP BY causa_padronizada, houve_transporte ORDER BY reais DESC
) TO 'dados_tratados/E3_sobra_limpa_por_causa.csv' (HEADER, DELIMITER ',');

-- Conformidade térmica da sobra limpa por filial
-- Sobra limpa com Risco Térmico (< 60 C) cruzada com transporte em Hot Box.
-- Temperaturas implausíveis são contadas à parte.
SELECT f.nome_unidade AS filial, d.status_sanitario, d.houve_transporte, COUNT(*) AS registros,
       ROUND(MIN(d.temp_plausivel), 1) AS temp_min_plausivel, COUNT(*) FILTER (WHERE d.f_temp_implausivel) AS temp_implausivel
FROM s_desp d JOIN s_filiais f USING (id_filial)
WHERE d.tipo = 'sobra_limpa'
GROUP BY f.nome_unidade, d.status_sanitario, d.houve_transporte ORDER BY filial, status_sanitario;

-- Exportação: desperdício por dia x filial x turno
COPY (
SELECT * FROM g_desp_turno ORDER BY data, id_filial, turno
) TO 'dados_tratados/E3_desperdicio_dia_filial_turno.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 6. Integração das fontes e alvo (grão: dia x filial x turno)
-- ---------------------------------------------------------------------

-- Gold: termometria por dia x filial (turno Almoço, único com aferições)
-- As aferições existem só no turno Almoço (07:30 e 11:15).
-- Por isso o efeito térmico só pode ser ligado ao turno Almoço do alvo; nos demais turnos fica NULO.
-- A conformidade usa a recalculada pela faixa RDC 216.
-- Rota negativa é descartada do máximo.
CREATE OR REPLACE VIEW g_termo_dia AS
SELECT data, id_filial, turno,
       COUNT(*)                                              AS afericoes,
       COUNT(*) FILTER (WHERE conforme_recalc IS NULL)       AS afericoes_indeterminadas,
       COUNT(*) FILTER (WHERE conforme_recalc = FALSE)       AS afericoes_nao_conformes,
       COUNT(*) FILTER (WHERE equipamento LIKE 'Expedicao%' AND conforme_recalc = FALSE) AS hotbox_nao_conforme,
       MAX(tempo_rota_min) FILTER (WHERE equipamento LIKE 'Expedicao%' AND NOT f_rota_negativa) AS rota_max_min,
       BOOL_OR(rota_acima_40min) FILTER (WHERE equipamento LIKE 'Expedicao%') AS rota_acima_40min
FROM s_termo2 GROUP BY data, id_filial, turno;

-- Gold: base do alvo (cardápio + desperdício + CMV por turno + térmica + cadastro)
-- A tabela de partida é o cardápio (um registro por dia x filial x turno programado), assim nenhum turno some quando falta pesagem ou CMV.
-- Todas as junções são por data, id_filial e turno normalizado.
-- As colunas de balança e de CMV ficam NULAS quando não existe registro (ausência não é zero).
CREATE OR REPLACE VIEW base_alvo AS
SELECT c.data,
       DATE_TRUNC('week', c.data)::DATE AS semana,
       STRFTIME(c.data, '%Y-%m') AS ano_mes,
       CASE DAYOFWEEK(c.data) WHEN 0 THEN 'Domingo' WHEN 1 THEN 'Segunda' WHEN 2 THEN 'Terca'
            WHEN 3 THEN 'Quarta' WHEN 4 THEN 'Quinta' WHEN 5 THEN 'Sexta' ELSE 'Sabado' END AS dia_semana,
       c.id_filial, f.nome_unidade AS filial, f.segmento_uan, f.recebe_hotbox, c.turno,
       c.prato_principal, c.pax_previsto, c.pax_servido AS pax_servido_cardapio,
       d.pax_servido AS pax_servido_balanca,
       CASE WHEN c.f_pax_servido_zero THEN NULL ELSE c.erro_pax_pct END AS erro_pax_pct,
       c.faturamento_real,
       CASE WHEN c.f_custo_invalido THEN NULL ELSE c.custo_real END AS custo_real,
       CASE WHEN c.f_custo_invalido OR c.f_pax_servido_zero THEN NULL
            ELSE c.custo_real / NULLIF(c.faturamento_real, 0) * 100 END AS cmv_pct,
       CASE WHEN c.f_custo_invalido OR c.f_pax_servido_zero THEN NULL
            ELSE (c.faturamento_real - c.custo_real) / NULLIF(c.faturamento_real, 0) * 100 END AS margem_pct,
       d.n_resto, d.resto_kg, d.resto_g_pax, d.sobra_limpa_kg, d.sobra_limpa_g_pax, d.pre_preparo_kg,
       d.desperdicio_reais_evitavel, d.cubas_gn_sobra, d.houve_transporte AS desp_houve_transporte,
       m.cmv_orcado, m.cmv_realizado, m.desvio_reais AS desvio_cmv_reais, m.desvio_pct AS desvio_cmv_pct,
       t.afericoes_nao_conformes AS termo_nao_conformes, t.hotbox_nao_conforme, t.rota_max_min, t.rota_acima_40min
FROM s_cardapio c
JOIN s_filiais f USING (id_filial)
LEFT JOIN g_desp_turno d ON d.data = c.data AND d.id_filial = c.id_filial AND d.turno = c.turno
LEFT JOIN g_cmv_turno  m ON m.data = c.data AND m.id_filial = c.id_filial AND m.turno = c.turno
LEFT JOIN g_termo_dia  t ON t.data = c.data AND t.id_filial = c.id_filial AND t.turno = c.turno;

-- Gold: alvo dia_nao_conforme em 3 estados (e a regra literal do roteiro)
-- Regra do roteiro: 1 se o resto-ingesta passa de 35 g por comensal servido OU o desvio de CMV do turno passa de 10%.
-- Os limiares são comparados SEM arredondar.
-- Estados: nao_conforme (qualquer componente medido acima da meta), conforme (os dois medidos e dentro da meta), indeterminado (algum componente ausente e nenhum acima da meta).
-- dia_nao_conforme_roteiro reproduz a regra literal, em que ausente conta como 0, apenas para comparação.
CREATE OR REPLACE VIEW alvo AS
WITH x AS (
  SELECT *,
         CASE WHEN resto_g_pax IS NULL THEN NULL WHEN resto_g_pax > 35 THEN 1 ELSE 0 END AS nc_resto,
         CASE WHEN desvio_cmv_pct IS NULL THEN NULL WHEN desvio_cmv_pct > 10 THEN 1 ELSE 0 END AS nc_cmv
  FROM base_alvo)
SELECT *,
       CASE WHEN nc_resto = 1 OR nc_cmv = 1 THEN 'nao_conforme'
            WHEN nc_resto = 0 AND nc_cmv = 0 THEN 'conforme'
            ELSE 'indeterminado' END AS alvo_estado,
       CASE WHEN nc_resto = 1 OR nc_cmv = 1 THEN 1
            WHEN nc_resto = 0 AND nc_cmv = 0 THEN 0 END AS alvo_binario,
       CASE WHEN resto_g_pax > 35 OR desvio_cmv_pct > 10 THEN 1 ELSE 0 END AS dia_nao_conforme_roteiro,
       CASE WHEN nc_resto IS NOT NULL AND nc_cmv IS NOT NULL THEN 1 ELSE 0 END AS alvo_completo
FROM x;

-- Cobertura do alvo e conferência de grão
-- Mostra quantas linhas têm o alvo conhecido.
-- A diferença entre nao_conformes e a regra literal indica o efeito de tratar ausente como zero.
SELECT COUNT(*) AS linhas, COUNT(DISTINCT (data::VARCHAR || '-' || id_filial || '-' || turno)) AS chaves_distintas,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       SUM(CASE WHEN alvo_estado = 'conforme' THEN 1 ELSE 0 END) AS conformes,
       SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) AS indeterminados,
       SUM(nc_resto) AS nc_por_resto, SUM(nc_cmv) AS nc_por_cmv,
       SUM(dia_nao_conforme_roteiro) AS nc_regra_literal
FROM alvo;

-- Sobreposição dos dois componentes do alvo
-- Tabela cruzada entre as duas condições (NULO = componente ausente).
-- Ajuda a ver quanto do alvo vem de cada regra.
SELECT nc_resto, nc_cmv, COUNT(*) AS linhas
FROM alvo GROUP BY nc_resto, nc_cmv ORDER BY nc_resto NULLS FIRST, nc_cmv NULLS FIRST;

-- Exportação: base do alvo (arquivo principal da E3)
-- Este é o CSV que o Python (E4/E5) e o Power BI (E6) consomem.
-- Contém colunas que formam o alvo (resto, desvio de CMV): a base modelável da E4 precisa removê-las.
COPY (
SELECT * FROM alvo ORDER BY data, id_filial, turno
) TO 'dados_tratados/E3_alvo_dia_filial_turno.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 7. Análises bivariadas com o alvo (sempre com n e linhas indeterminadas)
-- ---------------------------------------------------------------------

-- Alvo por tipologia (segmento_uan)
-- Tipologia oficial = segmento_uan.
-- pct_nao_conforme é calculado sobre os casos conhecidos (conforme + não conforme).
SELECT segmento_uan AS grupo, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_indeterminado
FROM alvo
GROUP BY 1 ORDER BY pct_nao_conforme DESC NULLS LAST;

-- Alvo por turno
-- O turno cria diferenças fortes no resto-ingesta: leia junto com a seção 5.
SELECT turno AS grupo, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_indeterminado
FROM alvo
GROUP BY 1 ORDER BY pct_nao_conforme DESC NULLS LAST;

-- Alvo por dia da semana
-- Com 180 dias há cerca de 25 observações por dia da semana e filial.
-- Leia com cautela.
SELECT dia_semana AS grupo, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_indeterminado
FROM alvo
GROUP BY 1 ORDER BY pct_nao_conforme DESC NULLS LAST;

-- Alvo por filial
SELECT filial AS grupo, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_indeterminado
FROM alvo
GROUP BY 1 ORDER BY pct_nao_conforme DESC NULLS LAST;

-- Alvo por preparação (prato principal)
-- Prato principal programado no cardápio do turno.
SELECT prato_principal AS grupo, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_indeterminado
FROM alvo
GROUP BY 1 ORDER BY pct_nao_conforme DESC NULLS LAST;

-- Alvo por mês
-- Sazonalidade mensal da janela de 6 meses (junho e dezembro são meses parciais).
SELECT ano_mes AS grupo, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_indeterminado
FROM alvo
GROUP BY 1 ORDER BY grupo;

-- Alvo por faixa de erro de pax (servido x previsto)
-- erro_pax_pct = (servido - previsto) / previsto.
-- Superestimar o pax tende a gerar sobra; a análise mostra a associação, não a causa.
SELECT CASE WHEN erro_pax_pct IS NULL THEN 'sem dado'
            WHEN erro_pax_pct < -10 THEN '1) servido >10% abaixo do previsto'
            WHEN erro_pax_pct < -2  THEN '2) servido 2% a 10% abaixo'
            WHEN erro_pax_pct <= 2  THEN '3) dentro de +/-2%'
            WHEN erro_pax_pct <= 10 THEN '4) servido 2% a 10% acima'
            ELSE '5) servido >10% acima do previsto' END AS grupo, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_indeterminado
FROM alvo
GROUP BY 1 ORDER BY grupo;

-- Alvo por recebimento via Hot Box
-- Unidades que recebem refeição transportada x unidades com produção local.
SELECT recebe_hotbox AS grupo, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END) AS nao_conformes,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'indeterminado' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_indeterminado
FROM alvo
GROUP BY 1 ORDER BY grupo;

-- Alvo por segmento e turno (cruzamento)
-- Cruzamento para separar o efeito do turno do efeito da tipologia.
-- Os subgrupos pequenos devem ser lidos com cuidado (veja n).
SELECT segmento_uan, turno, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme
FROM alvo GROUP BY segmento_uan, turno ORDER BY segmento_uan, turno;

-- Efeito térmico (hipótese H3): alvo no turno Almoço por conformidade térmica do dia
-- Compara dias com e sem não conformidade térmica (balcão, câmaras e Hot Box) e rota acima de 40 minutos.
-- A térmica só existe no turno Almoço.
-- É uma associação sujeita a confundimento.
SELECT CASE WHEN termo_nao_conformes IS NULL THEN 'sem aferição'
            WHEN termo_nao_conformes > 0 THEN 'houve não conformidade térmica' ELSE 'sem não conformidade' END AS termometria_dia,
       rota_acima_40min, COUNT(*) AS n,
       SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END) AS n_conhecido,
       ROUND(100.0 * SUM(CASE WHEN alvo_estado = 'nao_conforme' THEN 1 ELSE 0 END)
             / NULLIF(SUM(CASE WHEN alvo_estado <> 'indeterminado' THEN 1 ELSE 0 END), 0), 1) AS pct_nao_conforme
FROM alvo WHERE turno = 'almoco'
GROUP BY 1, 2 ORDER BY 1, 2;

-- ---------------------------------------------------------------------
-- 8. Proteínas, compras D-1, estoque PVPS/FEFO e termometria
-- ---------------------------------------------------------------------

-- Proteínas: perda real x limite, por pesagem
-- Lista as pesagens ordenadas pelo excesso de perda sobre o limite normativo (pontos percentuais).
-- f_medida_invalida marca as pesagens com apara negativa, perda negativa ou FC menor que 1, que não devem entrar em médias.
COPY (
SELECT data, unidade_codigo, id_filial, nome_proteina, tipo_proteina, fornecedor, lote,
       peso_bruto_kg, peso_limpo_kg, perda_pct, limite_perda_pct,
       ROUND(perda_pct - limite_perda_pct, 2) AS excesso_pp,
       ROUND(peso_bruto_kg / NULLIF(peso_limpo_kg, 0), 3) AS fc_calculado, fc_real, status_perda, f_medida_invalida
FROM s_prot ORDER BY excesso_pp DESC
) TO 'dados_tratados/E3_proteinas_perda.csv' (HEADER, DELIMITER ',');

-- Proteínas: status, perda e decomposição por fornecedor
-- A comparação por fornecedor é descritiva: descreve a associação entre fornecedor e perda, sem atribuir causa (a perda depende do produto, da unidade e do lote).
-- Pesagens com medida inválida ficam fora das médias.
SELECT COALESCE(fornecedor, '(sem fornecedor)') AS fornecedor, COUNT(*) AS pesagens,
       SUM(CASE WHEN status_perda <> 'DENTRO_DA_META' THEN 1 ELSE 0 END) AS fora_da_meta,
       ROUND(100.0 * SUM(CASE WHEN status_perda <> 'DENTRO_DA_META' THEN 1 ELSE 0 END) / COUNT(*), 1) AS pct_fora_da_meta,
       SUM(CASE WHEN status_perda = 'CRITICO_DESCONGELAMENTO' THEN 1 ELSE 0 END) AS criticos_descongelamento,
       ROUND(AVG(fc_real) FILTER (WHERE NOT f_medida_invalida), 3) AS fc_medio,
       ROUND(AVG(perda_pct) FILTER (WHERE NOT f_medida_invalida), 2) AS perda_media_pct,
       ROUND(SUM(descongelamento_kg) FILTER (WHERE NOT f_medida_invalida), 1) AS degelo_kg,
       ROUND(SUM(apara_kg) FILTER (WHERE NOT f_medida_invalida), 1) AS apara_kg,
       ROUND(SUM(rejeito_kg) FILTER (WHERE NOT f_medida_invalida), 1) AS rejeito_kg
FROM s_prot GROUP BY 1 ORDER BY pct_fora_da_meta DESC;

-- Proteínas: perda por tipo de proteína e unidade
-- O limite varia por produto; por isso se mostra a média dos limites.
-- A amplitude de FC dentro do mesmo grupo indica variabilidade operacional.
SELECT tipo_proteina, unidade_codigo, COUNT(*) AS pesagens,
       ROUND(AVG(perda_pct) FILTER (WHERE NOT f_medida_invalida), 2) AS perda_media_pct,
       ROUND(AVG(limite_perda_pct), 1) AS limite_medio_pct,
       ROUND(AVG(fc_real) FILTER (WHERE NOT f_medida_invalida), 3) AS fc_medio,
       ROUND(MAX(fc_real) FILTER (WHERE NOT f_medida_invalida) - MIN(fc_real) FILTER (WHERE NOT f_medida_invalida), 3) AS amplitude_fc
FROM s_prot GROUP BY tipo_proteina, unidade_codigo ORDER BY tipo_proteina, unidade_codigo;

-- Compras e requisição D-1: atendimento e pendências por tipo de movimento
-- Quantidades misturam unidades (kg, un, gl), por isso o atendimento é medido em valor.
-- Entregue acima do solicitado é limitado ao solicitado no atendimento e contado à parte.
-- Solicitações de compra aparecem com entrega zero porque estão em aberto, não por falha de fornecedor (o arquivo não traz fornecedor).
COPY (
SELECT tipo_movimento, COUNT(*) AS linhas,
       ROUND(SUM(qtd_solicitada * valor_unit), 2) AS valor_solicitado,
       ROUND(SUM(LEAST(qtd_entregue, qtd_solicitada) * valor_unit), 2) AS valor_entregue,
       ROUND(SUM(GREATEST(qtd_pendente, 0) * valor_unit), 2) AS valor_pendente,
       ROUND(100.0 * SUM(LEAST(qtd_entregue, qtd_solicitada) * valor_unit) / NULLIF(SUM(qtd_solicitada * valor_unit), 0), 1) AS atendimento_pct,
       SUM(CASE WHEN f_entregue_maior_que_solicitado THEN 1 ELSE 0 END) AS entregue_acima_do_solicitado
FROM s_compras GROUP BY tipo_movimento ORDER BY valor_pendente DESC
) TO 'dados_tratados/E3_compras_atendimento.csv' (HEADER, DELIMITER ',');

-- Compras: itens abaixo do estoque mínimo e pendências por filial
SELECT f.nome_unidade AS filial, COUNT(*) AS linhas,
       SUM(CASE WHEN c.saldo_estoque < c.estoque_minimo THEN 1 ELSE 0 END) AS abaixo_do_minimo,
       ROUND(SUM(GREATEST(c.qtd_pendente, 0) * c.valor_unit), 2) AS valor_pendente
FROM s_compras c JOIN s_filiais f USING (id_filial)
GROUP BY f.nome_unidade ORDER BY valor_pendente DESC;

-- Estoque FEFO: situação dos lotes e valor em risco
-- Estoque válido é pré-requisito para a previsão da hipótese H6.
-- A faixa usa os dias recalculados contra 2026-12-14.
-- Saldo negativo é tratado como 0 no valor (e aparece no Quality Gate).
SELECT CASE WHEN dias_para_vencer < 0 THEN '1) vencido'
            WHEN dias_para_vencer <= 7 THEN '2) vence em até 7 dias'
            WHEN dias_para_vencer <= 30 THEN '3) vence em 8 a 30 dias'
            ELSE '4) mais de 30 dias' END AS faixa_validade,
       COUNT(*) AS lotes, COUNT(DISTINCT id_filial) AS filiais,
       ROUND(SUM(GREATEST(saldo_lote, 0) * custo_unitario), 2) AS valor_em_estoque
FROM s_lotes GROUP BY 1 ORDER BY 1;

-- Estoque: lotes vencidos ou a vencer e itens abaixo do mínimo
COPY (
SELECT l.id_lote, f.nome_unidade AS filial, l.nome_item, l.fornecedor, l.lote, l.data_validade, l.dias_para_vencer,
       l.saldo_lote, l.estoque_minimo, l.custo_unitario,
       ROUND(GREATEST(l.saldo_lote, 0) * l.custo_unitario, 2) AS valor_em_estoque,
       l.status_estoque,
       CASE WHEN l.dias_para_vencer < 0 THEN 'vencido' WHEN l.dias_para_vencer <= 7 THEN 'vencendo' END AS risco_validade,
       (l.saldo_lote < l.estoque_minimo) AS abaixo_do_minimo
FROM s_lotes l JOIN s_filiais f USING (id_filial)
WHERE l.dias_para_vencer <= 7 OR l.saldo_lote < l.estoque_minimo OR l.saldo_lote < 0
ORDER BY l.dias_para_vencer, f.nome_unidade
) TO 'dados_tratados/E3_estoque_lotes_risco.csv' (HEADER, DELIMITER ',');

-- Termometria: conformidade RDC 216 por equipamento (recalculada)
-- IC térmico = logs conformes / logs com temperatura utilizável x 100.
-- Quente: balcão e caldeirão a 60 C ou mais, Hot Box a 65 C ou mais.
-- Frio: câmara de proteínas até 4 C, hortifrúti e laticínios até 5 C.
SELECT equipamento, houve_transporte, COUNT(*) AS afericoes,
       COUNT(*) FILTER (WHERE conforme_recalc IS NULL) AS indeterminadas,
       COUNT(*) FILTER (WHERE conforme_recalc = FALSE) AS nao_conformes,
       ROUND(100.0 * COUNT(*) FILTER (WHERE conforme_recalc) / NULLIF(COUNT(*) FILTER (WHERE conforme_recalc IS NOT NULL), 0), 1) AS ic_termico_pct
FROM s_termo2 GROUP BY equipamento, houve_transporte ORDER BY equipamento, houve_transporte;

-- Termometria: Hot Box por faixa de tempo de rota (hipótese H3)
-- Considera apenas expedições com transporte.
-- A faixa de 40 minutos vem do roteiro.
-- A associação entre rota longa e queda de temperatura é descritiva.
COPY (
SELECT CASE WHEN tempo_rota_min IS NULL OR tempo_rota_min < 0 THEN 'rota inválida'
            WHEN tempo_rota_min <= 20 THEN '1) até 20 min'
            WHEN tempo_rota_min <= 40 THEN '2) 21 a 40 min'
            ELSE '3) acima de 40 min' END AS faixa_rota,
       COUNT(*) AS afericoes,
       COUNT(*) FILTER (WHERE conforme_recalc IS NOT NULL) AS com_temperatura,
       COUNT(*) FILTER (WHERE conforme_recalc = FALSE) AS nao_conformes,
       ROUND(100.0 * COUNT(*) FILTER (WHERE conforme_recalc = FALSE) / NULLIF(COUNT(*) FILTER (WHERE conforme_recalc IS NOT NULL), 0), 1) AS pct_nao_conforme,
       ROUND(AVG(temp_plausivel), 1) AS temp_media
FROM s_termo2 WHERE equipamento LIKE 'Expedicao%' AND houve_transporte
GROUP BY 1 ORDER BY 1
) TO 'dados_tratados/E3_termometria_hotbox_rota.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 9. Conferências automáticas (OK ou FALHA) e reconciliação com os arquivos
-- ---------------------------------------------------------------------

-- Conferências automáticas
-- Reconcilia a Silver e o alvo com os totais dos arquivos de origem e confere identidades aritméticas.
-- Qualquer FALHA indica que uma regra ou uma junção foi alterada.
-- A última linha reúne as regras bloqueantes que devem ficar em zero.
CREATE OR REPLACE TABLE conferencias AS
WITH c(conferencia, esperado, obtido) AS (
  SELECT 'Silver cmv = linhas distintas do CSV', (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM b_cmv)), (SELECT COUNT(*) FROM s_cmv)
  UNION ALL SELECT 'Silver desperdício = linhas distintas do CSV', (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM b_desp)), (SELECT COUNT(*) FROM s_desp)
  UNION ALL SELECT 'Silver cardápio = linhas distintas do CSV', (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM b_card)), (SELECT COUNT(*) FROM s_cardapio)
  UNION ALL SELECT 'Silver termometria = linhas distintas do CSV', (SELECT COUNT(*) FROM (SELECT DISTINCT * FROM b_termo)), (SELECT COUNT(*) FROM s_termo2)
  UNION ALL SELECT 'Alvo tem 1 linha por turno do cardápio', (SELECT COUNT(*) FROM s_cardapio), (SELECT COUNT(*) FROM alvo)
  UNION ALL SELECT 'Alvo sem chaves duplicadas', (SELECT COUNT(*) FROM alvo), (SELECT COUNT(*) FROM (SELECT DISTINCT data, id_filial, turno FROM alvo))
  UNION ALL SELECT 'Estados do alvo somam o total', (SELECT COUNT(*) FROM alvo), (SELECT COUNT(*) FILTER (WHERE alvo_estado IN ('nao_conforme', 'conforme', 'indeterminado')) FROM alvo)
  UNION ALL SELECT 'Soma do CMV orçado: linhas = turnos', (SELECT ROUND(SUM(cmv_orcado), 2) FROM s_cmv), (SELECT ROUND(SUM(cmv_orcado), 2) FROM g_cmv_turno)
  UNION ALL SELECT 'Soma do CMV realizado: linhas = turnos', (SELECT ROUND(SUM(cmv_realizado), 2) FROM s_cmv), (SELECT ROUND(SUM(cmv_realizado), 2) FROM g_cmv_turno)
  UNION ALL SELECT 'Peso de sobra limpa válido: Silver = turnos', (SELECT ROUND(SUM(peso_kg), 2) FROM s_desp WHERE tipo = 'sobra_limpa' AND NOT f_peso_nao_positivo), (SELECT ROUND(SUM(sobra_limpa_kg), 2) FROM g_desp_turno)
  UNION ALL SELECT 'Resto-ingesta na Silver = kg de grupos com 1 registro', (SELECT ROUND(SUM(peso_kg), 2) FROM s_desp d WHERE tipo = 'resto_ingesta' AND NOT f_peso_nao_positivo AND (SELECT COUNT(*) FROM s_desp x WHERE x.tipo = 'resto_ingesta' AND x.data = d.data AND x.id_filial = d.id_filial AND x.turno = d.turno) = 1), (SELECT ROUND(SUM(resto_kg), 2) FROM g_desp_turno)
  UNION ALL SELECT 'Alvo: nc_resto bate com g/pax > 35 recalculado', (SELECT COUNT(*) FROM g_desp_turno g JOIN alvo a USING (data, id_filial, turno) WHERE g.resto_g_pax > 35), (SELECT SUM(nc_resto) FROM alvo)
  UNION ALL SELECT 'CMV % ponderado do cardápio = custo / faturamento válido', (SELECT ROUND(SUM(custo_real) / SUM(faturamento_real) * 100, 2) FROM alvo WHERE cmv_pct IS NOT NULL), (SELECT ROUND(SUM(custo_real) / SUM(faturamento_real) * 100, 2) FROM s_cardapio WHERE NOT f_custo_invalido AND NOT f_pax_servido_zero)
  UNION ALL SELECT 'Quality Gate: regras bloqueantes de aritmética sem violação', 0, (SELECT SUM(linhas_afetadas) FROM qg_scorecard WHERE regra IN ('CMV-10', 'CMV-11', 'PRO-02', 'PRO-04', 'COM-01', 'COM-03', 'FIL-01', 'DES-06', 'DES-09', 'DES-10', 'CAR-09', 'CAR-03', 'TER-08', 'CMV-13'))
)
SELECT conferencia, esperado, obtido, CASE WHEN esperado = obtido THEN 'OK' ELSE 'FALHA' END AS status
FROM c;

-- Resultado das conferências
SELECT * FROM conferencias ORDER BY status DESC, conferencia;

-- Exportação: conferências automáticas
COPY (
SELECT * FROM conferencias ORDER BY conferencia
) TO 'dados_tratados/E3_conferencias.csv' (HEADER, DELIMITER ',');
