-- ==============================================================================
-- E3 · CONSULTAS E INTEGRAÇÃO EM SQL — PROJETO PRATO CERTO / GASTROCORE ERP
-- Compatibilidade: SQLite 3.25+ (com math functions) e DuckDB
-- Fontes: 8 tabelas tratadas (Notebooks 01 a 08 — pasta dados_tratados/)
-- Regra do Alvo: dia_nao_conforme = 1 se resto_ingesto_g_pax > 35.0
--                OU desvio_cmv_pct_turno > 10.0; caso contrario, 0.
-- ==============================================================================

/* ------------------------------------------------------------------------------
   INSTRUÇÕES DE CARGA (descomente apenas se rodar direto no DuckDB CLI):
   ------------------------------------------------------------------------------
   CREATE OR REPLACE TABLE dim_filial AS SELECT * FROM read_csv_auto('dados_tratados/dim_filial.csv');
   CREATE OR REPLACE TABLE fato_cardapio AS SELECT * FROM read_csv_auto('dados_tratados/fato_cardapio.csv');
   CREATE OR REPLACE TABLE fato_consumo_cmv AS SELECT * FROM read_csv_auto('dados_tratados/fato_consumo_cmv.csv');
   CREATE OR REPLACE TABLE fato_desperdicio AS SELECT * FROM read_csv_auto('dados_tratados/fato_desperdicio.csv');
   CREATE OR REPLACE TABLE fato_termometria AS SELECT * FROM read_csv_auto('dados_tratados/fato_termometria.csv');
   CREATE OR REPLACE TABLE fato_processamento_proteinas AS SELECT * FROM read_csv_auto('dados_tratados/fato_processamento_proteinas.csv');
   CREATE OR REPLACE TABLE dim_estoque_lotes AS SELECT * FROM read_csv_auto('dados_tratados/dim_estoque_lotes.csv');
   CREATE OR REPLACE TABLE fato_requisicoes_compras AS SELECT * FROM read_csv_auto('dados_tratados/fato_requisicoes_compras.csv');
*/

-- ==============================================================================
-- VIEW BASE INTEGRADA NO GRÃO DIA × FILIAL × TURNO (2.160 registros)
-- Une cardápio, filiais, CMV agregado por turno, os 3 tipos de descarte e
-- termometria/açougue/requisições, criando o alvo dia_nao_conforme via CASE WHEN.
-- ==============================================================================
DROP VIEW IF EXISTS vw_dia_filial_turno;

CREATE VIEW vw_dia_filial_turno AS
WITH cmv_turno AS (
    SELECT
        chave_dft,
        COUNT(*) AS qtd_insumos_turno,
        ROUND(SUM(qtd_prevista_kg), 2) AS qtd_prev_total_kg,
        ROUND(SUM(qtd_real_kg), 2) AS qtd_real_total_kg,
        ROUND(SUM(cmv_orcado_reais), 2) AS cmv_orcado_turno_reais,
        ROUND(SUM(cmv_realizado_reais), 2) AS cmv_real_turno_reais,
        ROUND(SUM(cmv_realizado_reais - cmv_orcado_reais), 2) AS desvio_cmv_turno_reais,
        ROUND(SUM(cmv_realizado_reais - cmv_orcado_reais) * 100.0 / SUM(cmv_orcado_reais), 2) AS desvio_cmv_pct_turno,
        ROUND(SUM(CASE WHEN is_proteina = 1 THEN cmv_realizado_reais - cmv_orcado_reais ELSE 0 END), 2) AS desvio_proteinas_reais,
        ROUND(AVG(desvio_fc_pct), 2) AS desvio_fc_pct_medio
    FROM fato_consumo_cmv
    GROUP BY chave_dft
),
desp_turno AS (
    SELECT
        chave_dft,
        ROUND(SUM(CASE WHEN tipo_descarte = 'resto_ingesto' THEN peso_kg ELSE 0 END), 2) AS peso_resto_ingesto_kg,
        ROUND(MAX(CASE WHEN tipo_descarte = 'resto_ingesto' THEN peso_kg * 1000.0 / refeicoes_servidas_pax END), 2) AS resto_ingesto_g_pax,
        MAX(CASE WHEN tipo_descarte = 'resto_ingesto' THEN causa_padronizada END) AS causa_resto_ingesto,
        ROUND(SUM(CASE WHEN tipo_descarte = 'sobra_limpa' THEN peso_kg ELSE 0 END), 2) AS peso_sobra_limpa_kg,
        ROUND(SUM(CASE WHEN tipo_descarte = 'sobra_limpa' THEN custo_estimado_reais ELSE 0 END), 2) AS custo_sobra_limpa_reais,
        MAX(CASE WHEN tipo_descarte = 'sobra_limpa' THEN status_sanitario END) AS status_sanitario_sobra_limpa,
        MAX(CASE WHEN tipo_descarte = 'sobra_limpa' THEN causa_padronizada END) AS causa_sobra_limpa,
        ROUND(SUM(CASE WHEN tipo_descarte = 'pre_preparo' THEN peso_kg ELSE 0 END), 2) AS peso_pre_preparo_kg,
        ROUND(SUM(CASE WHEN tipo_descarte = 'pre_preparo' THEN custo_estimado_reais ELSE 0 END), 2) AS custo_pre_preparo_reais
    FROM fato_desperdicio
    GROUP BY chave_dft
),
term_turno AS (
    SELECT
        chave_dft,
        COUNT(conforme_rdc216_auditado) AS term_n_validas,
        SUM(CASE WHEN conforme_rdc216_auditado = 0 THEN 1 ELSE 0 END) AS term_n_nao_conformes,
        MAX(CASE WHEN papel_hotbox = 'chegada_satelite' THEN tempo_rota_min END) AS tempo_rota_hotbox_min,
        MAX(CASE WHEN papel_hotbox = 'chegada_satelite' THEN conforme_rdc216_auditado END) AS hotbox_conforme_rdc216
    FROM fato_termometria
    GROUP BY chave_dft
),
base_calc AS (
    SELECT
        c.chave_dft,
        c.data,
        c.mes,
        c.dia_semana,
        c.fim_de_semana,
        c.id_filial,
        f.sigla_filial,
        f.nome_unidade,
        f.tipologia AS segmento_uan,
        f.papel_operacional,
        f.recebe_transporte_hotbox,
        f.meta_cmv_percentual,
        c.turno,
        c.prato_principal,
        c.proteina_prato,
        c.pax_previsto,
        c.pax_servido,
        (c.pax_servido - c.pax_previsto) AS erro_pax,
        ROUND((c.pax_servido - c.pax_previsto) * 100.0 / c.pax_previsto, 2) AS erro_pax_pct,
        c.subgrupo_pequeno,
        c.faturamento_previsto_reais,
        c.faturamento_real_reais,
        m.cmv_orcado_turno_reais,
        m.cmv_real_turno_reais,
        m.desvio_cmv_turno_reais,
        m.desvio_cmv_pct_turno,
        ROUND(m.cmv_real_turno_reais * 100.0 / c.faturamento_real_reais, 2) AS cmv_pct_realizado,
        ROUND(100.0 - (m.cmv_real_turno_reais * 100.0 / c.faturamento_real_reais), 2) AS margem_bruta_pct,
        ROUND(m.cmv_real_turno_reais / c.pax_servido, 3) AS cmv_por_pax_reais,
        m.desvio_proteinas_reais,
        m.desvio_fc_pct_medio,
        d.peso_resto_ingesto_kg,
        d.resto_ingesto_g_pax,
        d.causa_resto_ingesto,
        d.peso_sobra_limpa_kg,
        ROUND(d.peso_sobra_limpa_kg * 1000.0 / c.pax_servido, 2) AS sobra_limpa_g_pax,
        d.custo_sobra_limpa_reais,
        d.status_sanitario_sobra_limpa,
        d.causa_sobra_limpa,
        d.peso_pre_preparo_kg,
        d.custo_pre_preparo_reais,
        ROUND(d.peso_resto_ingesto_kg + d.peso_sobra_limpa_kg + d.peso_pre_preparo_kg, 2) AS desperdicio_total_kg,
        ROUND((d.peso_resto_ingesto_kg + d.peso_sobra_limpa_kg + d.peso_pre_preparo_kg) / c.pax_servido, 4) AS desperdicio_kg_por_pax,
        ROUND(d.custo_sobra_limpa_reais + d.custo_pre_preparo_reais, 2) AS custo_desperdicio_direto_reais,
        ROUND((d.custo_sobra_limpa_reais + d.custo_pre_preparo_reais) / c.pax_servido, 4) AS custo_desperdicio_por_pax_reais,
        t.term_n_validas,
        t.term_n_nao_conformes,
        t.tempo_rota_hotbox_min,
        t.hotbox_conforme_rdc216,
        -- Componentes do Alvo
        CASE WHEN d.resto_ingesto_g_pax > 35.0 THEN 1 ELSE 0 END AS flag_resto_gt35g,
        CASE WHEN m.desvio_cmv_pct_turno > 10.0 THEN 1 ELSE 0 END AS flag_desvio_cmv_gt10,
        -- Variavel-alvo oficial (Prato Certo)
        CASE
            WHEN d.resto_ingesto_g_pax > 35.0 OR m.desvio_cmv_pct_turno > 10.0 THEN 1
            ELSE 0
        END AS dia_nao_conforme,
        CASE
            WHEN d.resto_ingesto_g_pax > 35.0 AND m.desvio_cmv_pct_turno > 10.0 THEN 'ambos_resto_e_cmv'
            WHEN d.resto_ingesto_g_pax > 35.0 THEN 'apenas_resto_gt35g'
            WHEN m.desvio_cmv_pct_turno > 10.0 THEN 'apenas_desvio_cmv_gt10'
            ELSE 'conforme'
        END AS motivo_nao_conformidade
    FROM fato_cardapio c
    INNER JOIN dim_filial f ON f.id_filial = c.id_filial
    INNER JOIN cmv_turno m  ON m.chave_dft = c.chave_dft
    INNER JOIN desp_turno d ON d.chave_dft = c.chave_dft
    LEFT  JOIN term_turno t ON t.chave_dft = c.chave_dft
)
SELECT * FROM base_calc;


-- ==============================================================================
-- Q01 · VISÃO EXPORTÁVEL DIA × FILIAL × TURNO (para Python e Power BI)
-- ==============================================================================
-- [EXPORT: E3_visao_dia_filial_turno.csv]
SELECT *
FROM vw_dia_filial_turno
ORDER BY data, id_filial, turno;


-- ==============================================================================
-- Q02 · BIVARIADA: TIPOLOGIA (SEGMENTO UAN) × ALVO dia_nao_conforme
-- ==============================================================================
-- [EXPORT: E3_bivariada_tipologia.csv]
SELECT
    segmento_uan AS tipologia,
    COUNT(*) AS qtd_turnos,
    SUM(dia_nao_conforme) AS turnos_nao_conformes,
    ROUND(AVG(dia_nao_conforme) * 100.0, 2) AS pct_nao_conforme,
    ROUND(AVG(flag_resto_gt35g) * 100.0, 2) AS pct_resto_gt35g,
    ROUND(AVG(flag_desvio_cmv_gt10) * 100.0, 2) AS pct_desvio_cmv_gt10,
    ROUND(AVG(resto_ingesto_g_pax), 2) AS resto_medio_g_pax,
    ROUND(SUM(cmv_real_turno_reais) * 100.0 / SUM(faturamento_real_reais), 2) AS cmv_ponderado_pct,
    ROUND(SUM(desvio_cmv_turno_reais) * 100.0 / SUM(cmv_orcado_turno_reais), 2) AS desvio_cmv_ponderado_pct,
    ROUND(SUM(desvio_cmv_turno_reais), 2) AS desvio_cmv_total_reais,
    ROUND(SUM(custo_desperdicio_direto_reais), 2) AS custo_desperdicio_direto_reais
FROM vw_dia_filial_turno
GROUP BY segmento_uan
ORDER BY pct_nao_conforme DESC;


-- ==============================================================================
-- Q03 · BIVARIADA: TURNO × ALVO (VALIDAÇÃO H1 — CEIA > ALMOÇO)
-- ==============================================================================
-- [EXPORT: E3_bivariada_turno.csv]
SELECT
    turno,
    COUNT(*) AS qtd_turnos,
    SUM(pax_servido) AS pax_servido_total,
    SUM(dia_nao_conforme) AS turnos_nao_conformes,
    ROUND(AVG(dia_nao_conforme) * 100.0, 2) AS pct_nao_conforme,
    ROUND(AVG(flag_resto_gt35g) * 100.0, 2) AS pct_resto_gt35g,
    ROUND(AVG(flag_desvio_cmv_gt10) * 100.0, 2) AS pct_desvio_cmv_gt10,
    ROUND(AVG(resto_ingesto_g_pax), 2) AS resto_medio_g_pax,
    ROUND(MIN(resto_ingesto_g_pax), 2) AS resto_min_g_pax,
    ROUND(MAX(resto_ingesto_g_pax), 2) AS resto_max_g_pax,
    ROUND(SUM(peso_sobra_limpa_kg), 1) AS sobra_limpa_total_kg,
    ROUND(SUM(custo_sobra_limpa_reais), 2) AS custo_sobra_limpa_reais
FROM vw_dia_filial_turno
GROUP BY turno
ORDER BY resto_medio_g_pax DESC;


-- ==============================================================================
-- Q04 · BIVARIADA: DIA DA SEMANA × ALVO dia_nao_conforme
-- ==============================================================================
-- [EXPORT: E3_bivariada_dia_semana.csv]
SELECT
    dia_semana,
    COUNT(*) AS qtd_turnos,
    SUM(pax_servido) AS pax_servido_total,
    SUM(dia_nao_conforme) AS turnos_nao_conformes,
    ROUND(AVG(dia_nao_conforme) * 100.0, 2) AS pct_nao_conforme,
    ROUND(AVG(resto_ingesto_g_pax), 2) AS resto_medio_g_pax,
    ROUND(AVG(sobra_limpa_g_pax), 2) AS sobra_limpa_media_g_pax,
    ROUND(SUM(desvio_cmv_turno_reais) * 100.0 / SUM(cmv_orcado_turno_reais), 2) AS desvio_cmv_pct,
    ROUND(AVG(erro_pax_pct), 2) AS erro_pax_medio_pct
FROM vw_dia_filial_turno
GROUP BY dia_semana
ORDER BY CASE dia_semana
    WHEN 'segunda' THEN 1 WHEN 'terca' THEN 2 WHEN 'quarta' THEN 3
    WHEN 'quinta'  THEN 4 WHEN 'sexta' THEN 5 WHEN 'sabado' THEN 6 ELSE 7
END;


-- ==============================================================================
-- Q05 · DESEMPENHO POR FILIAL: CMV REAL × META, DESPERDÍCIO E ALVO
-- ==============================================================================
-- [EXPORT: E3_bivariada_filial.csv]
SELECT
    id_filial,
    sigla_filial,
    nome_unidade,
    segmento_uan AS tipologia,
    COUNT(*) AS qtd_turnos,
    SUM(pax_servido) AS pax_servido_total,
    ROUND(SUM(faturamento_real_reais), 2) AS faturamento_real_reais,
    ROUND(SUM(cmv_real_turno_reais), 2) AS cmv_realizado_reais,
    ROUND(SUM(cmv_real_turno_reais) * 100.0 / SUM(faturamento_real_reais), 2) AS cmv_pct_realizado,
    MAX(meta_cmv_percentual) AS meta_cmv_filial_pct,
    ROUND((SUM(cmv_real_turno_reais) * 100.0 / SUM(faturamento_real_reais)) - MAX(meta_cmv_percentual), 2) AS gap_meta_cmv_pp,
    ROUND(SUM(desvio_cmv_turno_reais), 2) AS desvio_cmv_reais,
    ROUND(AVG(resto_ingesto_g_pax), 2) AS resto_medio_g_pax,
    ROUND(SUM(custo_sobra_limpa_reais), 2) AS custo_sobra_limpa_reais,
    ROUND(AVG(dia_nao_conforme) * 100.0, 2) AS pct_nao_conforme
FROM vw_dia_filial_turno
GROUP BY id_filial, sigla_filial, nome_unidade, segmento_uan
ORDER BY id_filial;


-- ==============================================================================
-- Q06 · CATEGORIA DE INSUMO × PERDA / DESVIO DE CMV EM R$
-- ==============================================================================
-- [EXPORT: E3_perda_categoria_insumo.csv]
WITH tot AS (
    SELECT SUM(cmv_realizado_reais - cmv_orcado_reais) AS total_desvio_reais
    FROM fato_consumo_cmv
)
SELECT
    c.categoria_insumo,
    COUNT(*) AS qtd_registros,
    ROUND(SUM(c.qtd_prevista_kg), 1) AS qtd_prevista_kg,
    ROUND(SUM(c.qtd_real_kg), 1) AS qtd_real_kg,
    ROUND(SUM(c.qtd_real_kg - c.qtd_prevista_kg), 1) AS excesso_kg,
    ROUND(SUM(c.cmv_orcado_reais), 2) AS cmv_orcado_reais,
    ROUND(SUM(c.cmv_realizado_reais), 2) AS cmv_realizado_reais,
    ROUND(SUM(c.cmv_realizado_reais - c.cmv_orcado_reais), 2) AS desvio_cmv_reais,
    ROUND(SUM(c.cmv_realizado_reais - c.cmv_orcado_reais) * 100.0 / SUM(c.cmv_orcado_reais), 2) AS desvio_cmv_pct,
    ROUND(SUM(c.cmv_realizado_reais - c.cmv_orcado_reais) * 100.0 / MAX(t.total_desvio_reais), 2) AS participacao_desvio_pct
FROM fato_consumo_cmv c
CROSS JOIN tot t
GROUP BY c.categoria_insumo
ORDER BY desvio_cmv_reais DESC;


-- ==============================================================================
-- Q07 · RANKING DE INSUMOS CRÍTICOS & CURVA ABC EMPÍRICA 80/15/5 (H2)
-- ==============================================================================
-- [EXPORT: E3_ranking_insumos_criticos.csv]
WITH por_insumo AS (
    SELECT
        nome_insumo,
        categoria_insumo,
        MAX(classificacao_abc_fonte) AS classe_abc_erp,
        ROUND(SUM(cmv_orcado_reais), 2) AS cmv_orcado_reais,
        ROUND(SUM(cmv_realizado_reais), 2) AS cmv_realizado_reais,
        ROUND(SUM(cmv_realizado_reais - cmv_orcado_reais), 2) AS desvio_cmv_reais,
        ROUND(SUM(cmv_realizado_reais - cmv_orcado_reais) * 100.0 / SUM(cmv_orcado_reais), 2) AS desvio_cmv_pct,
        ROUND(AVG(fator_correcao_teorico), 2) AS fc_teorico,
        ROUND(AVG(fator_correcao_real), 2) AS fc_real_medio
    FROM fato_consumo_cmv
    GROUP BY nome_insumo, categoria_insumo
),
abc_calc AS (
    SELECT
        *,
        ROUND(desvio_cmv_reais * 100.0 / SUM(desvio_cmv_reais) OVER (), 2) AS pct_desvio,
        ROUND(
            SUM(desvio_cmv_reais) OVER (ORDER BY desvio_cmv_reais DESC ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
            * 100.0 / SUM(desvio_cmv_reais) OVER (), 2
        ) AS acum_desvio_pct,
        ROUND(
            COALESCE(
                SUM(desvio_cmv_reais) OVER (ORDER BY desvio_cmv_reais DESC ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING),
                0
            ) * 100.0 / SUM(desvio_cmv_reais) OVER (), 2
        ) AS acum_anterior_pct
    FROM por_insumo
)
SELECT
    ROW_NUMBER() OVER (ORDER BY desvio_cmv_reais DESC) AS ranking,
    nome_insumo,
    categoria_insumo,
    classe_abc_erp,
    CASE
        WHEN acum_anterior_pct < 80.0 THEN 'Curva A'
        WHEN acum_anterior_pct < 95.0 THEN 'Curva B'
        ELSE 'Curva C'
    END AS classe_abc_desvio,
    cmv_orcado_reais,
    cmv_realizado_reais,
    desvio_cmv_reais,
    desvio_cmv_pct,
    pct_desvio,
    acum_desvio_pct,
    fc_teorico,
    fc_real_medio
FROM abc_calc
ORDER BY ranking;


-- ==============================================================================
-- Q08 · RANKING DE PREPARAÇÕES (PRATOS) COM MAIOR SOBRA LIMPA
-- ==============================================================================
-- [EXPORT: E3_ranking_preparacoes_sobra_limpa.csv]
SELECT
    ROW_NUMBER() OVER (ORDER BY SUM(peso_sobra_limpa_kg) DESC) AS ranking,
    prato_principal,
    proteina_prato,
    COUNT(*) AS qtd_turnos,
    SUM(pax_servido) AS pax_servido_total,
    ROUND(SUM(peso_sobra_limpa_kg), 1) AS sobra_limpa_total_kg,
    ROUND(AVG(peso_sobra_limpa_kg), 2) AS sobra_limpa_media_kg,
    ROUND(SUM(peso_sobra_limpa_kg) * 1000.0 / SUM(pax_servido), 2) AS sobra_limpa_ponderada_g_pax,
    ROUND(SUM(custo_sobra_limpa_reais), 2) AS custo_sobra_limpa_reais,
    ROUND(AVG(resto_ingesto_g_pax), 2) AS resto_medio_g_pax,
    ROUND(AVG(dia_nao_conforme) * 100.0, 2) AS pct_nao_conforme
FROM vw_dia_filial_turno
GROUP BY prato_principal, proteina_prato
ORDER BY sobra_limpa_total_kg DESC;


-- ==============================================================================
-- Q09 · AUDITORIA TÉRMICA RDC 216 & CORTE HOT BOX > 40 MIN (H3)
-- ==============================================================================
-- [EXPORT: E3_auditoria_termica_h3.csv]
SELECT
    equipamento,
    papel_hotbox,
    CASE
        WHEN papel_hotbox <> 'chegada_satelite' THEN 'NAO_APLICAVEL'
        WHEN tempo_rota_min IS NULL THEN 'ROTA_INVALIDA'
        WHEN tempo_rota_min > 40 THEN 'ACIMA_40_MIN'
        ELSE 'ATE_40_MIN'
    END AS faixa_rota,
    limite_referencia,
    COUNT(conforme_rdc216_auditado) AS leituras_validas,
    SUM(CASE WHEN conforme_rdc216_auditado = 1 THEN 1 ELSE 0 END) AS conformes,
    SUM(CASE WHEN conforme_rdc216_auditado = 0 THEN 1 ELSE 0 END) AS nao_conformes,
    ROUND(AVG(conforme_rdc216_auditado) * 100.0, 2) AS taxa_conformidade_pct,
    ROUND(AVG(temperatura_celsius), 2) AS temp_media_c,
    ROUND(AVG(tempo_rota_min), 2) AS rota_media_min
FROM fato_termometria
GROUP BY equipamento, papel_hotbox, faixa_rota, limite_referencia
ORDER BY taxa_conformidade_pct ASC, equipamento;


-- ==============================================================================
-- Q10 · QUEBRA DE PROTEÍNAS NO AÇOUGUE POR TIPO E FORNECEDOR (H4)
-- ==============================================================================
-- [EXPORT: E3_quebra_proteinas_h4.csv]
SELECT
    tipo_proteina,
    fornecedor,
    COUNT(*) AS qtd_lotes,
    ROUND(SUM(peso_bruto_kg), 1) AS peso_bruto_total_kg,
    ROUND(SUM(perda_degelo_kg), 1) AS perda_degelo_total_kg,
    ROUND(SUM(perda_total_kg_calc), 1) AS perda_total_kg,
    ROUND(SUM(perda_total_kg_calc) * 100.0 / SUM(peso_bruto_kg), 2) AS perda_ponderada_pct,
    ROUND(AVG(fator_correcao_calc), 2) AS fc_real_medio,
    ROUND(AVG(acima_limite_perda) * 100.0, 2) AS pct_lotes_acima_limite,
    ROUND(SUM(CASE WHEN excesso_perda_pp > 0 THEN peso_bruto_kg * excesso_perda_pp / 100.0 ELSE 0 END), 1) AS excesso_acima_teto_kg
FROM fato_processamento_proteinas
GROUP BY tipo_proteina, fornecedor
ORDER BY pct_lotes_acima_limite DESC, perda_total_kg DESC;


-- ==============================================================================
-- Q11 · DETECTOR DE ANOMALIAS Z-SCORE > +2,0 DP EM SQL PURO (H5)
-- Usa variância populacional (ddof = 0) idêntica ao pipeline_aponti_dados.py
-- ==============================================================================
-- [EXPORT: E3_anomalias_zscore_h5.csv]
WITH stats_glob AS (
    SELECT
        AVG(resto_ingesto_g_pax) AS mu,
        SQRT(AVG(resto_ingesto_g_pax * resto_ingesto_g_pax) - AVG(resto_ingesto_g_pax) * AVG(resto_ingesto_g_pax)) AS sigma
    FROM vw_dia_filial_turno
),
scored AS (
    SELECT
        v.chave_dft,
        v.data,
        v.sigla_filial,
        v.segmento_uan,
        v.turno,
        v.prato_principal,
        v.pax_servido,
        v.peso_resto_ingesto_kg,
        v.resto_ingesto_g_pax,
        ROUND((v.resto_ingesto_g_pax - s.mu) / s.sigma, 3) AS z_score_global_sql,
        ROUND(v.peso_resto_ingesto_kg - (v.pax_servido * 0.035), 2) AS excesso_acima_35g_kg,
        v.causa_resto_ingesto
    FROM vw_dia_filial_turno v
    CROSS JOIN stats_glob s
)
SELECT *
FROM scored
WHERE z_score_global_sql > 2.0
ORDER BY z_score_global_sql DESC, data;


-- ==============================================================================
-- Q12 · PREVISÃO SAZONAL SEMANAL DE COMPRAS DESCONTANDO LOTES VENCIDOS (H6)
-- ==============================================================================
-- [EXPORT: E3_previsao_compras_h6.csv]
WITH mapa_itens(nome_insumo, nome_item_estoque) AS (
    VALUES
        ('Acem Bovino em Cubos',      'Acem Bovino Congelado'),
        ('Peito de Frango Sem Osso',  'File de Frango Congelado'),
        ('Coxa e Sobrecoxa Desossada','Coxa com Sobrecoxa'),
        ('Arroz Parboilizado Tipo 1', 'Arroz Parboilizado 1kg'),
        ('Feijao Carioca Selecionado','Feijao Carioca')
),
dias_janela AS (
    SELECT dia_semana, COUNT(DISTINCT data) AS n_dias_janela
    FROM fato_cardapio
    GROUP BY dia_semana
),
dem_dia AS (
    SELECT
        c.id_filial,
        c.sigla_filial,
        m.nome_item_estoque,
        k.dia_semana,
        (COUNT(*) * 1.0 / d.n_dias_janela)
            * AVG(k.pax_previsto)
            * AVG((c.qtd_prevista_kg / c.fator_correcao_teorico) / k.pax_previsto)
            * AVG(c.fator_correcao_real) AS demanda_dia_calibrada_kg
    FROM fato_consumo_cmv c
    INNER JOIN mapa_itens m    ON m.nome_insumo = c.nome_insumo
    INNER JOIN fato_cardapio k ON k.chave_dft   = c.chave_dft
    INNER JOIN dias_janela d   ON d.dia_semana  = k.dia_semana
    GROUP BY c.id_filial, c.sigla_filial, m.nome_item_estoque, k.dia_semana, d.n_dias_janela
),
dem_sem AS (
    SELECT
        id_filial,
        sigla_filial,
        nome_item_estoque,
        ROUND(SUM(demanda_dia_calibrada_kg), 2) AS demanda_semanal_calibrada_kg
    FROM dem_dia
    GROUP BY id_filial, sigla_filial, nome_item_estoque
),
est_agg AS (
    SELECT
        id_filial,
        sigla_filial,
        nome_item,
        ROUND(SUM(saldo_lote), 2) AS estoque_total_contabil_kg,
        ROUND(SUM(CASE WHEN estoque_vencido = 1 THEN saldo_lote ELSE 0 END), 2) AS estoque_vencido_kg,
        ROUND(SUM(CASE WHEN estoque_vencido = 0 THEN saldo_lote ELSE 0 END), 2) AS estoque_valido_kg,
        MAX(custo_unitario_reais) AS custo_unitario_reais
    FROM dim_estoque_lotes
    GROUP BY id_filial, sigla_filial, nome_item
)
SELECT
    d.id_filial,
    d.sigla_filial,
    d.nome_item_estoque,
    d.demanda_semanal_calibrada_kg,
    e.estoque_total_contabil_kg,
    e.estoque_vencido_kg,
    e.estoque_valido_kg,
    ROUND(CASE WHEN d.demanda_semanal_calibrada_kg - e.estoque_total_contabil_kg > 0
               THEN d.demanda_semanal_calibrada_kg - e.estoque_total_contabil_kg ELSE 0 END, 2) AS compra_sem_descontar_vencidos_kg,
    ROUND(CASE WHEN d.demanda_semanal_calibrada_kg - e.estoque_valido_kg > 0
               THEN d.demanda_semanal_calibrada_kg - e.estoque_valido_kg ELSE 0 END, 2) AS compra_sugerida_h6_kg,
    ROUND(
        (CASE WHEN d.demanda_semanal_calibrada_kg - e.estoque_valido_kg > 0 THEN d.demanda_semanal_calibrada_kg - e.estoque_valido_kg ELSE 0 END)
      - (CASE WHEN d.demanda_semanal_calibrada_kg - e.estoque_total_contabil_kg > 0 THEN d.demanda_semanal_calibrada_kg - e.estoque_total_contabil_kg ELSE 0 END),
      2
    ) AS ruptura_evitada_kg,
    ROUND(
        (CASE WHEN d.demanda_semanal_calibrada_kg - e.estoque_valido_kg > 0 THEN d.demanda_semanal_calibrada_kg - e.estoque_valido_kg ELSE 0 END)
        * e.custo_unitario_reais,
        2
    ) AS custo_compra_h6_reais
FROM dem_sem d
INNER JOIN est_agg e
    ON e.id_filial = d.id_filial AND e.nome_item = d.nome_item_estoque
ORDER BY d.id_filial, d.nome_item_estoque;


-- ==============================================================================
-- Q13 · PROVA REAL DAS 10 MÉTRICAS-ÂNCORA (CONCILIAÇÃO SQL × PYTHON × EXCEL)
-- ==============================================================================
-- [EXPORT: E3_prova_real_10_metricas.csv]
WITH stats_z AS (
    SELECT
        AVG(resto_ingesto_g_pax) AS mu,
        SQRT(AVG(resto_ingesto_g_pax * resto_ingesto_g_pax) - AVG(resto_ingesto_g_pax) * AVG(resto_ingesto_g_pax)) AS sigma
    FROM vw_dia_filial_turno
)
SELECT 1 AS ordem, 'Total de turnos na base_analitica' AS metrica, CAST(COUNT(*) AS REAL) AS valor_sql FROM vw_dia_filial_turno
UNION ALL
SELECT 2, 'Total PAX servido (6 meses)', CAST(SUM(pax_servido) AS REAL) FROM vw_dia_filial_turno
UNION ALL
SELECT 3, 'Faturamento Real Total (R$)', ROUND(SUM(faturamento_real_reais), 2) FROM vw_dia_filial_turno
UNION ALL
SELECT 4, 'CMV Realizado Total (R$ — soma insumos)', ROUND(SUM(cmv_realizado_reais), 2) FROM fato_consumo_cmv
UNION ALL
SELECT 5, 'Desvio de CMV Total vs Orçado (R$)', ROUND(SUM(cmv_realizado_reais - cmv_orcado_reais), 2) FROM fato_consumo_cmv
UNION ALL
SELECT 6, 'Turnos Não Conformes (dia_nao_conforme = 1)', CAST(SUM(dia_nao_conforme) AS REAL) FROM vw_dia_filial_turno
UNION ALL
SELECT 7, 'Resto-Ingesta Médio na Ceia (g/PAX — H1)', ROUND(AVG(resto_ingesto_g_pax), 2) FROM vw_dia_filial_turno WHERE turno = 'ceia'
UNION ALL
SELECT 8, 'Turnos com Anomalia Z-Score > 2,0 (H5)', CAST(SUM(CASE WHEN (v.resto_ingesto_g_pax - s.mu) / s.sigma > 2.0 THEN 1 ELSE 0 END) AS REAL) FROM vw_dia_filial_turno v CROSS JOIN stats_z s
UNION ALL
SELECT 9, 'Custo Sobra Limpa Risco Térmico (R$ — H3)', ROUND(SUM(custo_sobra_limpa_reais), 2) FROM vw_dia_filial_turno WHERE status_sanitario_sobra_limpa = 'Risco Termico (<60C)'
UNION ALL
SELECT 10, 'Valor de Estoque Vencido Auditado em 14/12 (R$ — H6)', ROUND(SUM(valor_total_lote_reais), 2) FROM dim_estoque_lotes WHERE status_estoque_auditado = 'vencido'
ORDER BY ordem;
