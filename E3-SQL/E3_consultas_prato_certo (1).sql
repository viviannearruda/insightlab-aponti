-- =====================================================================
-- E3: Consultas e integração em SQL (DuckDB)
-- Projeto Prato Certo / GastroCore (desafio de Análise de Dados CESIC)
-- Execução: a partir da raiz do projeto, com os CSVs originais em dados_brutos/
--           e a pasta dados_tratados/ criada para receber as exportações.
-- Convenções: junções sempre por id_filial (nunca por nome) e por data.
--             NULO = dado ausente (não é zero).
-- =====================================================================

-- ---------------------------------------------------------------------
-- 1. Carga e conferência das fontes
-- ---------------------------------------------------------------------

CREATE OR REPLACE TABLE cmv AS
SELECT * FROM read_csv_auto('dados_brutos/gastrocore_consumo_cmv.csv');

CREATE OR REPLACE TABLE desperdicio AS
SELECT * FROM read_csv_auto('dados_brutos/gastrocore_desperdicio_rdc216.csv');

CREATE OR REPLACE TABLE filiais AS
SELECT * FROM read_csv_auto('dados_brutos/gastrocore_filiais_pe.csv');

CREATE OR REPLACE TABLE proteinas AS
SELECT * FROM read_csv_auto('dados_brutos/gastrocore_processamento_proteinas.csv');

CREATE OR REPLACE TABLE compras AS
SELECT * FROM read_csv_auto('dados_brutos/gastrocore_requisicoes_compras.csv');

-- Conferência: número de linhas por tabela
-- Esperado: cmv 20, desperdicio 30, filiais 5, proteinas 18, compras 18.
SELECT 'cmv' AS tabela, COUNT(*) AS linhas FROM cmv
UNION ALL SELECT 'desperdicio', COUNT(*) FROM desperdicio
UNION ALL SELECT 'filiais',     COUNT(*) FROM filiais
UNION ALL SELECT 'proteinas',   COUNT(*) FROM proteinas
UNION ALL SELECT 'compras',     COUNT(*) FROM compras;

-- Período coberto por cada fonte
-- CMV e desperdício cobrem 01 a 04/03/2026; proteínas e compras cobrem novembro/2026
-- Os períodos não se sobrepõem.
SELECT 'cmv' AS tabela, MIN(data_competencia) AS inicio, MAX(data_competencia) AS fim FROM cmv
UNION ALL SELECT 'desperdicio', MIN(data_registro), MAX(data_registro) FROM desperdicio
UNION ALL SELECT 'proteinas',   MIN(data_processamento), MAX(data_processamento) FROM proteinas
UNION ALL SELECT 'compras',     MIN(data_solicitacao), MAX(data_solicitacao) FROM compras;

-- Cobertura de chaves: unidades presentes em cada fonte
-- CMV e desperdício usam id_filial (1 a 5); proteínas e compras usam unidade_codigo (IND-01, HOSP-02, ESC-03)
-- Não há chave comum entre os dois grupos.
SELECT 'cmv' AS fonte, CAST(id_filial AS VARCHAR) AS unidade, COUNT(*) AS registros FROM cmv GROUP BY id_filial
UNION ALL SELECT 'desperdicio', CAST(id_filial AS VARCHAR), COUNT(*) FROM desperdicio GROUP BY id_filial
UNION ALL SELECT 'proteinas', unidade_codigo, COUNT(*) FROM proteinas GROUP BY unidade_codigo
UNION ALL SELECT 'compras',   unidade_codigo, COUNT(*) FROM compras GROUP BY unidade_codigo
ORDER BY fonte, unidade;

-- Filiais do cadastro e seus registros
-- A filial 5 (Vitória) consta no cadastro mas não tem registros de CMV nem de desperdício.
SELECT f.id_filial, f.nome_unidade,
       (SELECT COUNT(*) FROM cmv c         WHERE c.id_filial = f.id_filial) AS linhas_cmv,
       (SELECT COUNT(*) FROM desperdicio d WHERE d.id_filial = f.id_filial) AS linhas_desperdicio
FROM filiais f
ORDER BY f.id_filial;

-- Chaves órfãs: fatos cuja filial não existe no cadastro
-- Esperado: 0 nas duas fontes.
SELECT 'cmv' AS fonte, COUNT(*) AS linhas_orfas FROM cmv WHERE id_filial NOT IN (SELECT id_filial FROM filiais)
UNION ALL
SELECT 'desperdicio', COUNT(*) FROM desperdicio WHERE id_filial NOT IN (SELECT id_filial FROM filiais);

-- Por que juntar por id_filial e não por nome
-- O CMV grafa "Cozinha Satelite" (sem acento) e o cadastro "Cozinha Satélite"
-- A junção por nome perde as linhas de Suape.
SELECT COUNT(*)           AS linhas_cmv,
       COUNT(f.id_filial) AS casam_por_nome,
       COUNT(*) - COUNT(f.id_filial) AS perdidas_por_nome
FROM cmv c
LEFT JOIN filiais f ON c.nome_filial = f.nome_unidade;

-- ---------------------------------------------------------------------
-- 2. CMV: real × teórico, desvio e concentração
-- ---------------------------------------------------------------------

-- Conferência aritmética do CMV (recomposição)
-- Recalcula orçado, realizado e desvio a partir de quantidade x custo unitário
-- Tolerância de R$ 0,01
-- Esperado: 0 divergências.
SELECT SUM(CASE WHEN ABS(qtd_prevista_kg * custo_unitario_kg - cmv_orcado_reais)    > 0.01 THEN 1 ELSE 0 END) AS orcado_divergente,
       SUM(CASE WHEN ABS(qtd_real_kg     * custo_unitario_kg - cmv_realizado_reais) > 0.01 THEN 1 ELSE 0 END) AS realizado_divergente,
       SUM(CASE WHEN ABS((cmv_realizado_reais - cmv_orcado_reais) - desvio_cmv_reais) > 0.01 THEN 1 ELSE 0 END) AS desvio_divergente
FROM cmv;

-- CMV por linha: real × teórico, razão de FC e perda
-- razao_fc = FC real / FC teórico
-- perda = 1 - 1/FC
-- acima_10pct marca desvio de CMV acima da meta de 10% do CESIC
-- A junção com o cadastro é por id_filial.
CREATE OR REPLACE VIEW cmv_linha AS
SELECT c.id_consumo, c.data_competencia AS data, c.id_filial, f.nome_unidade AS filial,
       c.categoria_insumo, c.nome_insumo,
       c.qtd_prevista_kg, c.qtd_real_kg, c.custo_unitario_kg,
       c.cmv_orcado_reais, c.cmv_realizado_reais, c.desvio_cmv_reais,
       ROUND(c.desvio_cmv_reais / c.cmv_orcado_reais * 100, 2)        AS desvio_pct,
       c.fator_correcao_teorico, c.fator_correcao_real,
       ROUND(c.fator_correcao_real / c.fator_correcao_teorico, 3)     AS razao_fc,
       ROUND(c.qtd_real_kg / c.qtd_prevista_kg, 3)                    AS razao_qtd,
       ROUND((1 - 1 / c.fator_correcao_teorico) * 100, 1)             AS perda_teorica_pct,
       ROUND((1 - 1 / c.fator_correcao_real) * 100, 1)                AS perda_real_pct,
       CASE WHEN c.desvio_cmv_reais / c.cmv_orcado_reais > 0.10 THEN 1 ELSE 0 END AS acima_10pct,
       c.motivo_desvio
FROM cmv c
JOIN filiais f ON f.id_filial = c.id_filial;

-- Verificação da visão cmv_linha
-- Mostra as 10 linhas de maior desvio em R$.
SELECT data, filial, nome_insumo, desvio_cmv_reais, desvio_pct, razao_fc, perda_teorica_pct, perda_real_pct, acima_10pct
FROM cmv_linha
ORDER BY desvio_cmv_reais DESC
LIMIT 10;

-- Resumo geral do CMV
-- Esperado: orçado 102.025,50; realizado 109.563,35; desvio 7.537,85 (7,39%); 7 linhas acima de 10%.
SELECT COUNT(*) AS linhas,
       ROUND(SUM(cmv_orcado_reais), 2)    AS cmv_orcado,
       ROUND(SUM(cmv_realizado_reais), 2) AS cmv_realizado,
       ROUND(SUM(desvio_cmv_reais), 2)    AS desvio_reais,
       ROUND(SUM(desvio_cmv_reais) / SUM(cmv_orcado_reais) * 100, 2) AS desvio_pct,
       SUM(acima_10pct) AS linhas_acima_10pct
FROM cmv_linha;

-- CMV por dia × filial (base do alvo)
-- O arquivo de CMV não tem turno: o desvio do dia x filial vale para todos os turnos do dia
-- Combinações sem registro NÃO são desvio zero (CMV desconhecido)
-- Esperado: 10 linhas, só Caruaru em 04/03 acima de 10%.
CREATE OR REPLACE VIEW cmv_dia_filial AS
SELECT data, id_filial,
       ROUND(SUM(cmv_orcado_reais), 2)    AS cmv_orcado,
       ROUND(SUM(cmv_realizado_reais), 2) AS cmv_realizado,
       ROUND(SUM(desvio_cmv_reais), 2)    AS desvio_reais,
       ROUND(SUM(desvio_cmv_reais) / SUM(cmv_orcado_reais) * 100, 2) AS desvio_pct
FROM cmv_linha
GROUP BY data, id_filial;

-- Verificação de cmv_dia_filial
SELECT * FROM cmv_dia_filial ORDER BY data, id_filial;

-- CMV por filial
-- Recife concentra o dinheiro (cerca de 63% do desvio); Suape é a pior em percentual (cerca de 8,3%).
SELECT filial, COUNT(*) AS linhas,
       ROUND(SUM(cmv_orcado_reais), 2) AS cmv_orcado,
       ROUND(SUM(desvio_cmv_reais), 2) AS desvio_reais,
       ROUND(SUM(desvio_cmv_reais) / SUM(cmv_orcado_reais) * 100, 1)   AS desvio_pct,
       ROUND(SUM(desvio_cmv_reais) * 100.0 / SUM(SUM(desvio_cmv_reais)) OVER (), 1) AS pct_do_desvio
FROM cmv_linha
GROUP BY filial
ORDER BY desvio_reais DESC;

-- Perda em R$ por categoria de insumo
-- Hortifruti tem a maior razão de FC, mas a proteína bovina concentra a maior parte do desvio em R$ (cerca de 64,6%)
-- Atenção: várias categorias têm 1 ou 2 linhas.
COPY (
SELECT categoria_insumo, COUNT(*) AS linhas,
       ROUND(SUM(cmv_orcado_reais), 2) AS cmv_orcado,
       ROUND(SUM(desvio_cmv_reais), 2) AS desvio_reais,
       ROUND(SUM(desvio_cmv_reais) / SUM(cmv_orcado_reais) * 100, 1) AS desvio_pct,
       ROUND(SUM(desvio_cmv_reais) * 100.0 / SUM(SUM(desvio_cmv_reais)) OVER (), 1) AS pct_do_desvio,
       ROUND(AVG(razao_fc), 3) AS razao_fc_media,
       ROUND(AVG(custo_unitario_kg), 2) AS custo_medio_kg
FROM cmv_linha
GROUP BY categoria_insumo
ORDER BY desvio_reais DESC
) TO 'dados_tratados/E3_cmv_por_categoria.csv' (HEADER, DELIMITER ',');

-- Curva ABC por insumo: desvio × consumo (insumos críticos)
-- Classe A até 80% do acumulado, B até 95%, C acima; o insumo que cruza o limite entra na classe
-- Calculada sobre o DESVIO (pergunta de H2) e sobre o CONSUMO (CMV realizado), lado a lado
-- rotulo_abc_csv é o rótulo gravado no arquivo, só para comparação.
COPY (
WITH por_insumo AS (
    SELECT nome_insumo,
           ANY_VALUE(categoria_insumo) AS categoria_insumo,
           SUM(cmv_realizado_reais)    AS cmv_realizado,
           SUM(desvio_cmv_reais)       AS desvio_reais,
           ANY_VALUE(classificacao_abc) AS rotulo_abc_csv
    FROM cmv
    GROUP BY nome_insumo
),
acum AS (
    SELECT *,
           SUM(desvio_reais)   OVER (ORDER BY desvio_reais DESC, nome_insumo)   AS desvio_acum,
           SUM(desvio_reais)   OVER ()                                           AS desvio_total,
           SUM(cmv_realizado)  OVER (ORDER BY cmv_realizado DESC, nome_insumo)  AS consumo_acum,
           SUM(cmv_realizado)  OVER ()                                           AS consumo_total
    FROM por_insumo
)
SELECT nome_insumo, categoria_insumo,
       ROUND(cmv_realizado, 2) AS cmv_realizado,
       ROUND(desvio_reais, 2)  AS desvio_reais,
       ROUND(desvio_reais * 100.0 / desvio_total, 1) AS pct_desvio,
       ROUND(desvio_acum  * 100.0 / desvio_total, 1) AS pct_desvio_acumulado,
       CASE WHEN (desvio_acum - desvio_reais) * 1.0 / desvio_total < 0.80 THEN 'A'
            WHEN (desvio_acum - desvio_reais) * 1.0 / desvio_total < 0.95 THEN 'B' ELSE 'C' END AS classe_abc_desvio,
       CASE WHEN (consumo_acum - cmv_realizado) * 1.0 / consumo_total < 0.80 THEN 'A'
            WHEN (consumo_acum - cmv_realizado) * 1.0 / consumo_total < 0.95 THEN 'B' ELSE 'C' END AS classe_abc_consumo,
       rotulo_abc_csv
FROM acum
ORDER BY desvio_reais DESC
) TO 'dados_tratados/E3_cmv_por_insumo_abc.csv' (HEADER, DELIMITER ',');

-- Rótulo ABC do arquivo vs. ABC calculada sobre o consumo
-- Esperado: 5 insumos divergentes de 17 (feijão, coxa e sobrecoxa, mandioca, cenoura, queijo coalho)
-- O rótulo do arquivo é mais generoso que o cálculo.
WITH por_insumo AS (
    SELECT nome_insumo, SUM(cmv_realizado_reais) AS cmv_realizado, ANY_VALUE(classificacao_abc) AS rotulo
    FROM cmv GROUP BY nome_insumo
),
acum AS (
    SELECT *, SUM(cmv_realizado) OVER (ORDER BY cmv_realizado DESC, nome_insumo) AS acum,
              SUM(cmv_realizado) OVER () AS total
    FROM por_insumo
),
calc AS (
    SELECT nome_insumo, rotulo,
           CASE WHEN (acum - cmv_realizado) * 1.0 / total < 0.80 THEN 'A'
                WHEN (acum - cmv_realizado) * 1.0 / total < 0.95 THEN 'B' ELSE 'C' END AS classe_calculada
    FROM acum
)
SELECT COUNT(*) AS insumos,
       SUM(CASE WHEN REPLACE(rotulo, 'Curva ', '') <> classe_calculada THEN 1 ELSE 0 END) AS divergentes
FROM calc;

-- Exportação: CMV por linha, desvio por dia × filial
COPY (
SELECT * FROM cmv_linha ORDER BY data, id_filial, nome_insumo
) TO 'dados_tratados/E3_cmv_linha.csv' (HEADER, DELIMITER ',');

-- Exportação: CMV por dia × filial
COPY (
SELECT * FROM cmv_dia_filial ORDER BY data, id_filial
) TO 'dados_tratados/E3_cmv_dia_filial.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 3. Desperdício: kg, R$ e resto-ingesto por pax
-- ---------------------------------------------------------------------

-- Conferência do resto-ingesto em g/pax
-- Recalcula g/pax = peso_kg x 1000 / pax e compara com o valor gravado no arquivo
-- Esperado: 0 divergentes (13 registros de resto-ingesto).
SELECT COUNT(*) AS registros_resto_ingesto,
       SUM(CASE WHEN ABS(peso_kg * 1000.0 / refeicoes_produzidas_pax - resto_ingesta_por_pax_gramas) > 0.1 THEN 1 ELSE 0 END) AS divergentes
FROM desperdicio
WHERE tipo_descarte LIKE 'Resto Ingesta%';

-- Desperdício por tipo de descarte
-- O custo do resto-ingesto vem zerado no arquivo, então o desperdício em R$ está subestimado
-- A sobra limpa responde por cerca de 90% do valor registrado.
SELECT tipo_descarte, COUNT(*) AS registros,
       ROUND(SUM(peso_kg), 1)              AS kg,
       ROUND(SUM(custo_estimado_reais), 2) AS reais,
       ROUND(SUM(custo_estimado_reais) * 100.0 / SUM(SUM(custo_estimado_reais)) OVER (), 1) AS pct_do_valor
FROM desperdicio
GROUP BY tipo_descarte
ORDER BY reais DESC;

-- Desperdício agregado por dia × filial × turno (grão do alvo)
-- Cada dia x filial x turno vira uma linha
-- O pax é o mesmo em todos os registros do grupo (conferido)
-- resto_ingesto_kg fica NULO quando não há registro de resto-ingesto no grupo; esse NULO não é zero (o arquivo grava 0,0 nas linhas de sobra limpa como valor ausente).
CREATE OR REPLACE VIEW desp_dia_filial_turno AS
SELECT data_registro AS data, id_filial, turno,
       MAX(refeicoes_produzidas_pax) AS pax,
       SUM(CASE WHEN tipo_descarte LIKE 'Sobra Limpa%'          THEN peso_kg END) AS sobra_limpa_kg,
       SUM(CASE WHEN tipo_descarte LIKE 'Resto Ingesta%'        THEN peso_kg END) AS resto_ingesto_kg,
       SUM(CASE WHEN tipo_descarte LIKE 'Perda em Pre-Preparo%' THEN peso_kg END) AS pre_preparo_kg,
       SUM(peso_kg)              AS descarte_total_kg,
       SUM(custo_estimado_reais) AS descarte_reais,
       COUNT(*)                  AS registros
FROM desperdicio
GROUP BY data_registro, id_filial, turno;

-- Indicadores de desperdício por pax
-- resto_ingesto_g_pax usa a meta do CESIC de 35 g/pax
-- descarte_reais_por_pax está subestimado porque o resto-ingesto vem com custo zero.
CREATE OR REPLACE VIEW desp_indicadores AS
SELECT *,
       ROUND(resto_ingesto_kg * 1000.0 / NULLIF(pax, 0), 1) AS resto_ingesto_g_pax,
       ROUND(sobra_limpa_kg   * 1000.0 / NULLIF(pax, 0), 1) AS sobra_limpa_g_pax,
       ROUND(descarte_total_kg * 1000.0 / NULLIF(pax, 0), 1) AS descarte_g_pax,
       ROUND(descarte_reais / NULLIF(pax, 0), 4)             AS descarte_reais_por_pax
FROM desp_dia_filial_turno;

-- Verificação de desp_indicadores
-- Esperado: 16 linhas.
SELECT * FROM desp_indicadores ORDER BY data, id_filial, turno;

-- Desperdício e resto-ingesto por filial
-- Suape tem o maior resto-ingesto: os 4 grupos dia x turno com resto-ingesto passam de 35 g/pax.
SELECT f.nome_unidade AS filial,
       COUNT(*) AS grupos_dia_turno,
       ROUND(SUM(i.descarte_total_kg), 1)  AS descarte_kg,
       ROUND(SUM(i.descarte_reais), 2)     AS descarte_reais,
       ROUND(AVG(i.resto_ingesto_g_pax), 1) AS resto_ingesto_g_pax_medio,
       SUM(CASE WHEN i.resto_ingesto_g_pax > 35 THEN 1 ELSE 0 END) AS grupos_acima_35g
FROM desp_indicadores i
JOIN filiais f ON f.id_filial = i.id_filial
GROUP BY f.nome_unidade
ORDER BY resto_ingesto_g_pax_medio DESC NULLS LAST;

-- Conformidade térmica da sobra limpa
-- Registros de sobra limpa por status sanitário
-- Os registros abaixo de 60 C são de Suape.
SELECT f.nome_unidade AS filial, d.status_sanitario,
       COUNT(*) AS registros,
       ROUND(MIN(d.temp_afericao_celsius), 1) AS temp_min
FROM desperdicio d
JOIN filiais f ON f.id_filial = d.id_filial
WHERE d.tipo_descarte LIKE 'Sobra Limpa%'
GROUP BY f.nome_unidade, d.status_sanitario
ORDER BY filial, status_sanitario;

-- Ranking da sobra limpa por motivo declarado
-- O arquivo não traz o nome da preparação; o motivo_declarado (texto livre) é o mais próximo disponível
-- Limitação a registrar.
COPY (
SELECT motivo_declarado,
       COUNT(*) AS registros,
       ROUND(SUM(peso_kg), 1)              AS kg,
       ROUND(SUM(custo_estimado_reais), 2) AS reais
FROM desperdicio
WHERE tipo_descarte LIKE 'Sobra Limpa%'
GROUP BY motivo_declarado
ORDER BY reais DESC
) TO 'dados_tratados/E3_sobra_limpa_por_motivo.csv' (HEADER, DELIMITER ',');

-- Exportação: desperdício por dia × filial × turno
COPY (
SELECT * FROM desp_indicadores ORDER BY data, id_filial, turno
) TO 'dados_tratados/E3_desperdicio_dia_filial_turno.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 4. Integração das fontes e criação do alvo
-- ---------------------------------------------------------------------

-- Base do alvo: desperdício + cadastro + CMV
-- Grão: dia x filial x turno
-- Parte do desperdício (que tem turno) e junta o CMV por dia x filial com LEFT JOIN, para não perder linhas quando não há CMV
-- Todas as junções são por id_filial e data.
CREATE OR REPLACE VIEW base_alvo AS
SELECT i.data,
       CASE dayofweek(i.data) WHEN 0 THEN 'Domingo' WHEN 1 THEN 'Segunda' WHEN 2 THEN 'Terca'
            WHEN 3 THEN 'Quarta' WHEN 4 THEN 'Quinta' WHEN 5 THEN 'Sexta' ELSE 'Sabado' END AS dia_semana,
       i.id_filial, f.nome_unidade AS filial, f.tipo_operacao, i.turno, i.pax,
       i.sobra_limpa_kg, i.resto_ingesto_kg, i.pre_preparo_kg, i.descarte_total_kg, i.descarte_reais,
       i.resto_ingesto_g_pax, i.descarte_g_pax, i.descarte_reais_por_pax,
       c.cmv_orcado, c.cmv_realizado, c.desvio_reais AS desvio_cmv_reais, c.desvio_pct AS desvio_cmv_pct
FROM desp_indicadores i
JOIN filiais f ON f.id_filial = i.id_filial
LEFT JOIN cmv_dia_filial c ON c.data = i.data AND c.id_filial = i.id_filial;

-- Alvo dia_nao_conforme
-- Regra do roteiro: 1 quando o resto-ingesto passa de 35 g/pax OU o desvio de CMV passa de 10%; caso contrário 0
-- DECISÃO: quando um dos componentes está ausente (NULO), a comparação é falsa e o dia conta como 0 pela regra do roteiro; alvo_completo = 1 marca as linhas em que os DOIS componentes existem, para não esconder a incerteza
-- dia_nao_conforme_estrito: 1 se há violação comprovada, 0 só com os dois componentes dentro da meta, NULO se indeterminado
-- Os limites são comparados antes do arredondamento.
CREATE OR REPLACE VIEW alvo AS
SELECT *,
       CASE WHEN resto_ingesto_kg * 1000.0 / pax > 35 THEN 1 ELSE 0 END AS nc_resto,
       CASE WHEN desvio_cmv_reais / cmv_orcado > 0.10 THEN 1 ELSE 0 END AS nc_cmv,
       CASE WHEN resto_ingesto_g_pax IS NOT NULL AND desvio_cmv_pct IS NOT NULL THEN 1 ELSE 0 END AS alvo_completo,
       CASE WHEN resto_ingesto_kg * 1000.0 / pax > 35 OR desvio_cmv_reais / cmv_orcado > 0.10 THEN 1 ELSE 0 END AS dia_nao_conforme,
       CASE WHEN resto_ingesto_kg * 1000.0 / pax > 35 OR desvio_cmv_reais / cmv_orcado > 0.10 THEN 1
            WHEN resto_ingesto_kg * 1000.0 / pax <= 35 AND desvio_cmv_reais / cmv_orcado <= 0.10 THEN 0
       END AS dia_nao_conforme_estrito
FROM base_alvo;

-- Cobertura do alvo
-- Esperado: 16 linhas, 6 não conformes e apenas 10 com os dois componentes presentes
-- A amostra é pequena: todo resultado deve informar o n.
SELECT COUNT(*)                                AS linhas_dia_filial_turno,
       SUM(dia_nao_conforme)                   AS nao_conformes,
       SUM(CASE WHEN resto_ingesto_g_pax IS NOT NULL THEN 1 ELSE 0 END) AS com_resto_ingesto,
       SUM(CASE WHEN desvio_cmv_pct      IS NOT NULL THEN 1 ELSE 0 END) AS com_cmv,
       SUM(alvo_completo)                      AS com_os_dois
FROM alvo;

-- Dias x filial do CMV que têm desperdício
-- Mostra quantas das 10 combinações de CMV conseguem ser ligadas ao desperdício.
SELECT COUNT(*) AS cmv_dia_filial,
       SUM(CASE WHEN EXISTS (SELECT 1 FROM desperdicio d
                             WHERE d.data_registro = c.data AND d.id_filial = c.id_filial)
                THEN 1 ELSE 0 END) AS com_desperdicio
FROM cmv_dia_filial c;

-- Exportação: base do alvo (arquivo principal da E3)
-- Este é o CSV que o Python (E4/E5) e o Power BI (E6) consomem.
COPY (
SELECT * FROM alvo ORDER BY data, id_filial, turno
) TO 'dados_tratados/E3_alvo_dia_filial_turno.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 5. Análises bivariadas com o alvo
-- ---------------------------------------------------------------------

-- Alvo por turno
-- Atenção ao n: o almoço tem 13 das 16 linhas; ceia e jantar têm 1 e 2.
SELECT turno, COUNT(*) AS n, SUM(dia_nao_conforme) AS nao_conformes,
       ROUND(100.0 * SUM(dia_nao_conforme) / COUNT(*), 1) AS pct_nao_conforme
FROM alvo
GROUP BY turno
ORDER BY n DESC;

-- Alvo por filial
-- Suape concentra os dias não conformes.
SELECT filial, COUNT(*) AS n, SUM(dia_nao_conforme) AS nao_conformes,
       ROUND(100.0 * SUM(dia_nao_conforme) / COUNT(*), 1) AS pct_nao_conforme
FROM alvo
GROUP BY filial
ORDER BY pct_nao_conforme DESC, n DESC;

-- Alvo por tipologia (tipo_operacao do cadastro)
-- O cadastro NÃO traz industrial/hospitalar/escolar; usa-se o tipo_operacao como está
-- Limitação a registrar.
SELECT tipo_operacao, COUNT(*) AS n, SUM(dia_nao_conforme) AS nao_conformes,
       ROUND(100.0 * SUM(dia_nao_conforme) / COUNT(*), 1) AS pct_nao_conforme
FROM alvo
GROUP BY tipo_operacao
ORDER BY pct_nao_conforme DESC, n DESC;

-- Alvo por dia da semana
-- Só 4 dias (01 a 04/03) e 7 das 16 linhas caem num domingo: a leitura por dia da semana é fraca e não permite conclusão.
SELECT dia_semana, COUNT(*) AS n, SUM(dia_nao_conforme) AS nao_conformes,
       ROUND(100.0 * SUM(dia_nao_conforme) / COUNT(*), 1) AS pct_nao_conforme
FROM alvo
GROUP BY dia_semana
ORDER BY n DESC;

-- Alvo restrito às linhas com os dois componentes
-- Mesma leitura por filial, apenas com linhas em que resto-ingesto e CMV existem (alvo_completo = 1).
SELECT filial, COUNT(*) AS n, SUM(dia_nao_conforme) AS nao_conformes
FROM alvo
WHERE alvo_completo = 1
GROUP BY filial
ORDER BY n DESC;

-- ---------------------------------------------------------------------
-- 6. Insumos críticos, proteínas e compras
-- ---------------------------------------------------------------------

-- Proteínas: perda real vs. limite
-- Lista as pesagens ordenadas pelo excesso de perda sobre o limite (pontos percentuais)
-- Esperado: 8 de 18 acima do limite
-- O filé de frango varia de FC 1,20 a 1,54 entre unidades.
COPY (
SELECT data_processamento AS data, unidade_codigo, nome_proteina, tipo_proteina,
       peso_bruto_kg, peso_limpo_kg, perda_pct, limite_perda_pct,
       ROUND(perda_pct - limite_perda_pct, 1) AS excesso_pp,
       ROUND(peso_bruto_kg / peso_limpo_kg, 3) AS fc_calculado,
       fator_correcao_real, status_perda
FROM proteinas
ORDER BY excesso_pp DESC
) TO 'dados_tratados/E3_proteinas_perda.csv' (HEADER, DELIMITER ',');

-- Proteínas acima do limite por unidade
SELECT unidade_codigo, COUNT(*) AS pesagens,
       SUM(CASE WHEN perda_pct > limite_perda_pct THEN 1 ELSE 0 END) AS acima_do_limite,
       ROUND(AVG(fator_correcao_real), 3) AS fc_medio
FROM proteinas
GROUP BY unidade_codigo
ORDER BY acima_do_limite DESC;

-- Compras: atendimento e pendências por tipo de movimento
-- As quantidades misturam unidades (kg, un, etc.); por isso o atendimento é medido em VALOR (entregue x solicitado)
-- As solicitações de compra aparecem com 0% porque estão em aberto, não por falha de fornecedor (o arquivo não traz fornecedor).
COPY (
SELECT tipo_movimento, COUNT(*) AS linhas,
       ROUND(SUM(qtd_solicitada * valor_unit_estimado), 2) AS valor_solicitado,
       ROUND(SUM(qtd_entregue   * valor_unit_estimado), 2) AS valor_entregue,
       ROUND(SUM(qtd_pendente   * valor_unit_estimado), 2) AS valor_pendente,
       ROUND(100.0 * SUM(qtd_entregue * valor_unit_estimado)
                   / NULLIF(SUM(qtd_solicitada * valor_unit_estimado), 0), 1) AS atendimento_pct
FROM compras
GROUP BY tipo_movimento
ORDER BY valor_pendente DESC
) TO 'dados_tratados/E3_compras_atendimento.csv' (HEADER, DELIMITER ',');

-- ---------------------------------------------------------------------
-- 6B. Tratamento das limitações
-- ---------------------------------------------------------------------

-- Intervalo de não conformidade por filial
-- pct_minimo supõe todo indeterminado conforme; pct_maximo supõe todo indeterminado não conforme
COPY (
SELECT filial, COUNT(*) AS n,
       COUNT(*) FILTER (WHERE dia_nao_conforme_estrito = 1)     AS nao_conformes,
       COUNT(*) FILTER (WHERE dia_nao_conforme_estrito = 0)     AS conformes,
       COUNT(*) FILTER (WHERE dia_nao_conforme_estrito IS NULL) AS indeterminados,
       ROUND(100.0 * COUNT(*) FILTER (WHERE dia_nao_conforme_estrito = 1) / COUNT(*), 1) AS pct_minimo,
       ROUND(100.0 * COUNT(*) FILTER (WHERE dia_nao_conforme_estrito IS DISTINCT FROM 0) / COUNT(*), 1) AS pct_maximo
FROM alvo
GROUP BY filial
ORDER BY pct_minimo DESC
) TO 'dados_tratados/E3_alvo_limites_por_filial.csv' (HEADER, DELIMITER ',');

-- Sensibilidade: alvo no grão dia x filial
-- O CMV entra uma única vez por dia
-- O resto-ingesto é ponderado pelo pax dos turnos medidos
-- A média diária pode diluir um turno ruim: ver turnos_acima_35g
COPY (
WITH d AS (
    SELECT data, id_filial, filial,
           COUNT(*) AS turnos,
           COUNT(resto_ingesto_kg) AS turnos_com_resto,
           SUM(resto_ingesto_kg) * 1000.0 / SUM(pax) FILTER (WHERE resto_ingesto_kg IS NOT NULL) AS resto_g_pax,
           COUNT(*) FILTER (WHERE resto_ingesto_kg * 1000.0 / pax > 35) AS turnos_acima_35g,
           ANY_VALUE(desvio_cmv_reais / cmv_orcado) AS desvio_cmv
    FROM alvo
    GROUP BY data, id_filial, filial
)
SELECT data, id_filial, filial, turnos, turnos_com_resto, turnos_acima_35g,
       ROUND(resto_g_pax, 1) AS resto_ingesto_g_pax, ROUND(desvio_cmv * 100, 2) AS desvio_cmv_pct,
       CASE WHEN resto_g_pax > 35 OR desvio_cmv > 0.10 THEN 1
            WHEN turnos_com_resto = turnos AND resto_g_pax <= 35 AND desvio_cmv <= 0.10 THEN 0
       END AS dia_nao_conforme_estrito
FROM d
ORDER BY data, id_filial
) TO 'dados_tratados/E3_alvo_dia_filial.csv' (HEADER, DELIMITER ',');

-- Cenário de custo do resto-ingesto (estimativa)
-- ESTIMATIVA, não é dado medido
-- Usa o custo por kg implícito no próprio arquivo: aparas (5,50) e sobra limpa (14,00, valor mais frequente)
COPY (
SELECT id_registro, data_registro, id_filial, turno, peso_kg,
       custo_estimado_reais AS custo_registrado,
       ROUND(peso_kg * 5.5, 2)  AS cenario_baixo_5_50_kg,
       ROUND(peso_kg * 14.0, 2) AS cenario_alto_14_kg
FROM desperdicio
WHERE tipo_descarte LIKE 'Resto Ingesta%'
ORDER BY id_registro
) TO 'dados_tratados/E3_resto_ingesto_cenario_custo.csv' (HEADER, DELIMITER ',');

-- Classificação manual da sobra limpa
-- Leitura manual do motivo_declarado
-- preparacao NULA quando o texto não cita o prato
CREATE OR REPLACE TABLE classif_sobra (id_registro INTEGER, preparacao VARCHAR, causa VARCHAR);

-- Carga da classificação
INSERT INTO classif_sobra VALUES
 (1,'Arroz com castanhas','Excesso de producao'), (4,NULL,'Termica ou transporte'),
 (6,'Legumes ao vapor','Nao informada'),          (8,'Feijao de corda','Nao informada'),
 (10,NULL,'Nao informada'),                       (12,'Sopa de legumes','Excesso de producao'),
 (14,'Arroz integral e feijao carioca','Nao informada'), (17,NULL,'Termica ou transporte'),
 (19,'Pure de batata','Excesso de producao'),     (21,'Frango ensopado','Nao informada'),
 (23,'Macarrao penne ao sugo','Nao informada'),   (25,NULL,'Nao informada'),
 (27,NULL,'Previsao de publico'),                 (29,NULL,'Nao informada'),
 (30,NULL,'Nao informada');

-- Sobra limpa classificada
COPY (
SELECT d.id_registro, d.data_registro, d.id_filial, d.turno, d.peso_kg, d.custo_estimado_reais,
       c.preparacao, c.causa, d.motivo_declarado
FROM desperdicio d
LEFT JOIN classif_sobra c USING (id_registro)
WHERE d.tipo_descarte LIKE 'Sobra Limpa%'
ORDER BY d.id_registro
) TO 'dados_tratados/E3_sobra_limpa_classificada.csv' (HEADER, DELIMITER ',');

-- Sobra limpa por causa
SELECT c.causa, COUNT(*) AS registros, ROUND(SUM(d.peso_kg),1) AS kg,
       ROUND(SUM(d.custo_estimado_reais),2) AS reais
FROM desperdicio d JOIN classif_sobra c USING (id_registro)
GROUP BY c.causa ORDER BY reais DESC;

-- Dimensão das unidades operacionais
-- Fonte: carga inicial de kitchen_units no schema.sql v0.3.0
-- Vale só para proteínas e compras, não para as filiais de PE
CREATE OR REPLACE TABLE dim_unidade_operacional AS
SELECT * FROM (VALUES ('IND-01','industrial'), ('HOSP-02','hospitalar'), ('ESC-03','escolar'))
AS t(unidade_codigo, tipologia);

-- Proteínas por tipologia
COPY (
SELECT u.tipologia, COUNT(*) AS pesagens,
       COUNT(*) FILTER (WHERE p.perda_pct > p.limite_perda_pct) AS acima_do_limite,
       ROUND(SUM(p.perda_total_kg) / SUM(p.peso_bruto_kg) * 100, 1) AS perda_ponderada_pct
FROM proteinas p JOIN dim_unidade_operacional u USING (unidade_codigo)
GROUP BY u.tipologia ORDER BY perda_ponderada_pct DESC
) TO 'dados_tratados/E3_proteinas_por_tipologia.csv' (HEADER, DELIMITER ',');
