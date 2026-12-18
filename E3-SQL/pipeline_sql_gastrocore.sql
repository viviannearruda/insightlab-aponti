-- Schemas para separar carga bruta/tipada (stg) e modelagem/views (dw)
CREATE SCHEMA IF NOT EXISTS stg;
CREATE SCHEMA IF NOT EXISTS dw;

-- 3.1 Dimensão de filiais
CREATE OR REPLACE TABLE stg.filiais_pe AS
SELECT
    CAST(id_filial AS INTEGER) AS id_filial,
    TRIM(CAST(codigo_unidade AS VARCHAR)) AS codigo_unidade,
    TRIM(CAST(nome_unidade AS VARCHAR)) AS nome_unidade,
    TRIM(CAST(regiao AS VARCHAR)) AS regiao,
    TRIM(CAST(cidade AS VARCHAR)) AS cidade,
    TRIM(CAST(uf AS VARCHAR)) AS uf,
    TRIM(CAST(tipo_operacao AS VARCHAR)) AS tipo_operacao,
    CAST(capacidade_refeicoes_dia AS DOUBLE) AS capacidade_refeicoes_dia,
    CAST(meta_cmv_percentual AS DOUBLE) AS meta_cmv_percentual,
    TRIM(CAST(codigo_erp_unidade AS VARCHAR)) AS codigo_erp_unidade,
    TRIM(CAST(segmento_uan AS VARCHAR)) AS segmento_uan
FROM read_csv_auto('/content/dados_tratados_csv/Filiais_pe.csv', header = TRUE);

-- 3.2 Requisições de compras (frente P5)
CREATE OR REPLACE TABLE stg.requisicoes_compras AS
SELECT
    TRIM(CAST(tipo_movimento AS VARCHAR)) AS tipo_movimento,
    CAST(data_solicitacao AS DATE) AS data_solicitacao,
    TRIM(CAST(unidade_codigo AS VARCHAR)) AS unidade_codigo,
    LOWER(TRIM(CAST(turno AS VARCHAR))) AS turno,
    TRIM(CAST(categoria_item AS VARCHAR)) AS categoria_item,
    TRIM(CAST(nome_item AS VARCHAR)) AS nome_item,
    UPPER(TRIM(CAST(unidade_medida AS VARCHAR))) AS unidade_medida,
    CAST(saldo_estoque AS DOUBLE) AS saldo_estoque,
    CAST(qtd_solicitada AS DOUBLE) AS qtd_solicitada,
    CAST(qtd_entregue AS DOUBLE) AS qtd_entregue,
    CAST(qtd_pendente AS DOUBLE) AS qtd_pendente,
    CAST(valor_unit_estimado AS DOUBLE) AS valor_unit_estimado,
    CAST(valor_total_estimado AS DOUBLE) AS valor_total_estimado,
    CAST(id_filial AS INTEGER) AS id_filial,
    TRIM(CAST(nome_filial AS VARCHAR)) AS nome_filial,
    CAST(estoque_minimo AS DOUBLE) AS estoque_minimo,
    TRIM(CAST(lote AS VARCHAR)) AS lote,
    TRY_CAST(data_validade AS DATE) AS data_validade,
    CAST(alerta_ruptura AS BOOLEAN) AS alerta_ruptura
FROM read_csv_auto('/content/dados_tratados_csv/Requisicoes_compras.csv', header = TRUE);

-- 3.3 Estoque por lotes (frente P5)
CREATE OR REPLACE TABLE stg.estoque_lotes AS
SELECT
    TRIM(CAST(id_lote AS VARCHAR)) AS id_lote,
    CAST(id_filial AS INTEGER) AS id_filial,
    TRIM(CAST(codigo_erp_unidade AS VARCHAR)) AS codigo_erp_unidade,
    TRIM(CAST(nome_filial AS VARCHAR)) AS nome_filial,
    TRIM(CAST(categoria_item AS VARCHAR)) AS categoria_item,
    TRIM(CAST(nome_item AS VARCHAR)) AS nome_item,
    UPPER(TRIM(CAST(unidade_medida AS VARCHAR))) AS unidade_medida,
    TRIM(CAST(lote AS VARCHAR)) AS lote,
    TRIM(CAST(fornecedor AS VARCHAR)) AS fornecedor,
    CAST(data_recebimento AS DATE) AS data_recebimento,
    TRY_CAST(data_validade AS DATE) AS data_validade,
    CAST(dias_para_vencer AS INTEGER) AS dias_para_vencer,
    CAST(saldo_lote AS DOUBLE) AS saldo_lote,
    CAST(estoque_minimo AS DOUBLE) AS estoque_minimo,
    CAST(custo_unitario_reais AS DOUBLE) AS custo_unitario_reais,
    CAST(valor_total_lote_reais AS DOUBLE) AS valor_total_lote_reais,
    TRIM(CAST(status_estoque AS VARCHAR)) AS status_estoque,
    CAST(alerta_vencido AS BOOLEAN) AS alerta_vencido
FROM read_csv_auto('/content/dados_tratados_csv/Estoque_lotes.csv', header = TRUE);

-- 3.4 Processamento de proteínas
CREATE OR REPLACE TABLE stg.processamento_proteinas AS
SELECT
    CAST(data_processamento AS DATE) AS data_processamento,
    TRIM(CAST(unidade_codigo AS VARCHAR)) AS unidade_codigo,
    LOWER(TRIM(CAST(turno AS VARCHAR))) AS turno,
    TRIM(CAST(tipo_proteina AS VARCHAR)) AS tipo_proteina,
    TRIM(CAST(nome_proteina AS VARCHAR)) AS nome_proteina,
    CAST(peso_bruto_kg AS DOUBLE) AS peso_bruto_kg,
    CAST(peso_limpo_kg AS DOUBLE) AS peso_limpo_kg,
    CAST(perda_total_kg AS DOUBLE) AS perda_total_kg,
    CAST(perda_pct AS DOUBLE) AS perda_pct,
    CAST(fator_correcao_real AS DOUBLE) AS fator_correcao_real,
    CAST(limite_perda_pct AS DOUBLE) AS limite_perda_pct,
    TRIM(CAST(status_perda AS VARCHAR)) AS status_perda,
    CAST(id_filial AS INTEGER) AS id_filial,
    TRIM(CAST(fornecedor AS VARCHAR)) AS fornecedor,
    TRIM(CAST(lote AS VARCHAR)) AS lote
FROM read_csv_auto('/content/dados_tratados_csv/Processamento_proteinas.csv', header = TRUE);

-- 3.5 Consumo e CMV
CREATE OR REPLACE TABLE stg.consumo_cmv AS
SELECT
    CAST(id_consumo AS BIGINT) AS id_consumo,
    CAST(data_competencia AS DATE) AS data_competencia,
    CAST(id_filial AS INTEGER) AS id_filial,
    TRIM(CAST(codigo_erp_unidade AS VARCHAR)) AS codigo_erp_unidade,
    TRIM(CAST(categoria_insumo AS VARCHAR)) AS categoria_insumo,
    TRIM(CAST(nome_insumo AS VARCHAR)) AS nome_insumo,
    CAST(qtd_prevista_kg AS DOUBLE) AS qtd_prevista_kg,
    CAST(qtd_real_kg AS DOUBLE) AS qtd_real_kg,
    CAST(cmv_orcado_reais AS DOUBLE) AS cmv_orcado_reais,
    CAST(cmv_realizado_reais AS DOUBLE) AS cmv_realizado_reais,
    CAST(desvio_cmv_reais AS DOUBLE) AS desvio_cmv_reais,
    CAST(desvio_cmv_percentual AS DOUBLE) AS desvio_cmv_percentual,
    TRIM(CAST(classificacao_abc AS VARCHAR)) AS classificacao_abc,
    CAST(fator_correcao_teorico AS DOUBLE) AS fator_correcao_teorico,
    CAST(fator_correcao_real AS DOUBLE) AS fator_correcao_real,
    LOWER(TRIM(CAST(turno AS VARCHAR))) AS turno,
    CAST(faturamento_turno_reais AS DOUBLE) AS faturamento_turno_reais,
    CAST(cmv_percentual_realizado AS DOUBLE) AS cmv_percentual_realizado
FROM read_csv_auto('/content/dados_tratados_csv/Consumo_cmv.csv', header = TRUE);

-- 3.6 Cardápios e faturamento
CREATE OR REPLACE TABLE stg.cardapios_faturamento AS
SELECT
    CAST(data_competencia AS DATE) AS data_competencia,
    CAST(id_filial AS INTEGER) AS id_filial,
    TRIM(CAST(codigo_erp_unidade AS VARCHAR)) AS codigo_erp_unidade,
    LOWER(TRIM(CAST(turno AS VARCHAR))) AS turno,
    CAST(pax_previsto AS DOUBLE) AS pax_previsto,
    CAST(pax_servido AS DOUBLE) AS pax_servido,
    CAST(faturamento_previsto_reais AS DOUBLE) AS faturamento_previsto_reais,
    CAST(faturamento_real_reais AS DOUBLE) AS faturamento_real_reais,
    TRY_CAST(custo_total_realizado_reais AS DOUBLE) AS custo_total_realizado_reais,
    CAST(cmv_percentual AS DOUBLE) AS cmv_percentual,
    CAST(margem_bruta_percentual AS DOUBLE) AS margem_bruta_percentual
FROM read_csv_auto('/content/dados_tratados_csv/Cardapios_faturamento.csv', header = TRUE);

-- 3.7 Desperdício RDC 216
CREATE OR REPLACE TABLE stg.desperdicio_rdc216 AS
SELECT
    CAST(data_registro AS DATE) AS data_registro,
    CAST(id_filial AS INTEGER) AS id_filial,
    TRIM(CAST(codigo_erp_unidade AS VARCHAR)) AS codigo_erp_unidade,
    LOWER(TRIM(CAST(turno AS VARCHAR))) AS turno,
    TRIM(CAST(tipo_descarte AS VARCHAR)) AS tipo_descarte,
    CAST(peso_kg AS DOUBLE) AS peso_kg,
    TRY_CAST(custo_estimado_reais AS DOUBLE) AS custo_estimado_reais,
    CAST(refeicoes_produzidas_pax AS DOUBLE) AS refeicoes_produzidas_pax,
    TRY_CAST(refeicoes_servidas_pax AS DOUBLE) AS refeicoes_servidas_pax,
    CAST(resto_ingesta_por_pax_gramas AS DOUBLE) AS resto_ingesta_por_pax_gramas,
    TRY_CAST(temp_afericao_celsius AS DOUBLE) AS temp_afericao_celsius,
    TRIM(CAST(status_sanitario AS VARCHAR)) AS status_sanitario,
    TRIM(CAST(causa_padronizada AS VARCHAR)) AS causa_padronizada
FROM read_csv_auto('/content/dados_tratados_csv/Desperdicio_rdc216.csv', header = TRUE);

-- 3.8 Termometria RDC 216
CREATE OR REPLACE TABLE stg.termometria_rdc216 AS
SELECT
    CAST(data_registro AS DATE) AS data_registro,
    CAST(id_filial AS INTEGER) AS id_filial,
    TRIM(CAST(codigo_erp_unidade AS VARCHAR)) AS codigo_erp_unidade,
    LOWER(TRIM(CAST(turno AS VARCHAR))) AS turno,
    TRIM(CAST(cadeia_termica AS VARCHAR)) AS cadeia_termica,
    TRY_CAST(temperatura_celsius AS DOUBLE) AS temperatura_celsius,
    CAST(conforme_rdc216 AS BOOLEAN) AS conforme_rdc216
FROM read_csv_auto('/content/dados_tratados_csv/Termometria_rdc216.csv', header = TRUE);

-- ------------------------------------------------------------------------------
-- ETAPA 4: Views analíticas (camada DW)
-- ------------------------------------------------------------------------------
-- 4.1 CMV agregado por dia x filial (evita multiplicação ao cruzar com turno)
CREATE OR REPLACE VIEW dw.vw_cmv_dia_filial AS
SELECT
    id_filial,
    data_competencia AS data_ref,
    SUM(cmv_orcado_reais) AS cmv_orcado_total,
    SUM(cmv_realizado_reais) AS cmv_realizado_total,
    SUM(desvio_cmv_reais) AS desvio_cmv_total,
    CASE
        WHEN SUM(cmv_orcado_reais) > 0
        THEN (SUM(desvio_cmv_reais) / SUM(cmv_orcado_reais)) * 100.0
        ELSE NULL
    END AS desvio_cmv_pct
FROM stg.consumo_cmv
GROUP BY 1, 2;

-- 4.2 Desperdício agregado por dia x filial x turno
-- Resto-ingesto considera apenas linhas > 0 (zero em sobra limpa não é medição válida)
CREATE OR REPLACE VIEW dw.vw_desperdicio_dia_filial_turno AS
SELECT
    id_filial,
    data_registro AS data_ref,
    turno,
    SUM(peso_kg) AS peso_descarte_kg,
    SUM(custo_estimado_reais) AS custo_descarte_total,
    AVG(CASE WHEN resto_ingesta_por_pax_gramas > 0 THEN resto_ingesta_por_pax_gramas END) AS resto_ingesta_g_pax,
    SUM(CASE WHEN tipo_descarte ILIKE '%sobra limpa%' THEN peso_kg ELSE 0 END) AS sobra_limpa_kg,
    SUM(CASE WHEN tipo_descarte ILIKE '%resto ingesta%' THEN peso_kg ELSE 0 END) AS resto_ingesta_kg
FROM stg.desperdicio_rdc216
GROUP BY 1, 2, 3;

-- 4.3 Visão P5: Compras, pendências e alertas de ruptura
CREATE OR REPLACE VIEW dw.vw_compras_ruptura_p5 AS
SELECT
    r.id_filial,
    f.nome_unidade,
    r.unidade_codigo,
    r.data_solicitacao,
    r.turno,
    r.categoria_item,
    r.nome_item,
    r.unidade_medida,
    r.saldo_estoque,
    r.qtd_solicitada,
    r.qtd_entregue,
    r.qtd_pendente,
    r.valor_total_estimado,
    r.alerta_ruptura,
    CASE WHEN r.data_validade IS NULL THEN TRUE ELSE FALSE END AS sem_data_validade
FROM stg.requisicoes_compras r
LEFT JOIN stg.filiais_pe f
    ON f.id_filial = r.id_filial;

-- 4.4 Visão P5: Estoque por lote e alertas de vencimento
CREATE OR REPLACE VIEW dw.vw_estoque_validade_p5 AS
SELECT
    e.id_filial,
    f.nome_unidade,
    e.codigo_erp_unidade,
    e.id_lote,
    e.nome_item,
    e.unidade_medida,
    e.saldo_lote,
    e.estoque_minimo,
    e.dias_para_vencer,
    e.valor_total_lote_reais,
    e.status_estoque,
    e.alerta_vencido
FROM stg.estoque_lotes e
LEFT JOIN stg.filiais_pe f
    ON f.id_filial = e.id_filial;

-- ------------------------------------------------------------------------------
-- ETAPA 5: Tabela principal do alvo (dia x filial x turno)
-- ------------------------------------------------------------------------------
CREATE OR REPLACE TABLE dw.alvo_dia_filial_turno AS
SELECT
    d.data_ref,
    d.id_filial,
    f.codigo_unidade,
    f.nome_unidade,
    f.segmento_uan,
    d.turno,
    c.cmv_orcado_total,
    c.cmv_realizado_total,
    c.desvio_cmv_total,
    c.desvio_cmv_pct,
    d.peso_descarte_kg,
    d.custo_descarte_total,
    d.sobra_limpa_kg,
    d.resto_ingesta_kg,
    d.resto_ingesta_g_pax,
    CASE
        WHEN d.resto_ingesta_g_pax IS NOT NULL AND c.desvio_cmv_pct IS NOT NULL
        THEN TRUE ELSE FALSE
    END AS alvo_completo,
    CASE
        WHEN COALESCE(d.resto_ingesta_g_pax > 35, FALSE)
          OR COALESCE(c.desvio_cmv_pct > 10, FALSE)
        THEN 1 ELSE 0
    END AS dia_nao_conforme
FROM dw.vw_desperdicio_dia_filial_turno d
LEFT JOIN dw.vw_cmv_dia_filial c
    ON c.id_filial = d.id_filial
   AND c.data_ref = d.data_ref
LEFT JOIN stg.filiais_pe f
    ON f.id_filial = d.id_filial;

-- ------------------------------------------------------------------------------
-- ETAPA 6: Exportar saídas finais para CSV
-- ------------------------------------------------------------------------------
COPY dw.alvo_dia_filial_turno TO '/content/dados_sql/alvo_dia_filial_turno.csv' (HEADER, DELIMITER ',');
COPY dw.vw_compras_ruptura_p5 TO '/content/dados_sql/compras_ruptura_p5.csv' (HEADER, DELIMITER ',');
COPY dw.vw_estoque_validade_p5 TO '/content/dados_sql/estoque_validade_p5.csv' (HEADER, DELIMITER ',');
-- 1. Compras, pendências e alertas de ruptura (escopo completo)
CREATE OR REPLACE VIEW dw.vw_compras_ruptura AS
SELECT
    r.id_filial,
    f.nome_unidade,
    r.unidade_codigo,
    r.data_solicitacao,
    r.turno,
    r.categoria_item,
    r.nome_item,
    r.unidade_medida,
    r.saldo_estoque,
    r.qtd_solicitada,
    r.qtd_entregue,
    r.qtd_pendente,
    r.valor_total_estimado,
    r.alerta_ruptura,
    CASE WHEN r.data_validade IS NULL THEN TRUE ELSE FALSE END AS sem_data_validade
FROM stg.requisicoes_compras r
LEFT JOIN stg.filiais_pe f
    ON f.id_filial = r.id_filial;

-- 2. Estoque por lote e alertas de vencimento (escopo completo)
CREATE OR REPLACE VIEW dw.vw_estoque_validade AS
SELECT
    e.id_filial,
    f.nome_unidade,
    e.codigo_erp_unidade,
    e.id_lote,
    e.nome_item,
    e.unidade_medida,
    e.saldo_lote,
    e.estoque_minimo,
    e.dias_para_vencer,
    e.valor_total_lote_reais,
    e.status_estoque,
    e.alerta_vencido
FROM stg.estoque_lotes e
LEFT JOIN stg.filiais_pe f
    ON f.id_filial = e.id_filial;

-- 3. Cardápios e faturamento
CREATE OR REPLACE VIEW dw.vw_cardapios_faturamento AS
SELECT
    c.id_filial,
    f.nome_unidade,
    f.segmento_uan,
    c.data_competencia AS data_ref,
    c.turno,
    c.pax_previsto,
    c.pax_servido,
    c.faturamento_previsto_reais,
    c.faturamento_real_reais,
    c.custo_total_realizado_reais,
    c.cmv_percentual,
    c.margem_bruta_percentual
FROM stg.cardapios_faturamento c
LEFT JOIN stg.filiais_pe f
    ON f.id_filial = c.id_filial;

-- 4. Processamento de proteínas (perdas reais vs. limite)
CREATE OR REPLACE VIEW dw.vw_proteinas_perda AS
SELECT
    p.id_filial,
    f.nome_unidade,
    p.unidade_codigo,
    p.data_processamento AS data_ref,
    p.turno,
    p.tipo_proteina,
    p.nome_proteina,
    p.fornecedor,
    p.lote,
    p.peso_bruto_kg,
    p.peso_limpo_kg,
    p.perda_total_kg,
    p.perda_pct,
    p.limite_perda_pct,
    p.fator_correcao_real,
    p.status_perda
FROM stg.processamento_proteinas p
LEFT JOIN stg.filiais_pe f
    ON f.id_filial = p.id_filial;

-- 5. Termometria RDC 216
CREATE OR REPLACE VIEW dw.vw_termometria_conformidade AS
SELECT
    t.id_filial,
    f.nome_unidade,
    t.codigo_erp_unidade,
    t.data_registro AS data_ref,
    t.turno,
    t.cadeia_termica,
    t.temperatura_celsius,
    t.conforme_rdc216
FROM stg.termometria_rdc216 t
LEFT JOIN stg.filiais_pe f
    ON f.id_filial = t.id_filial;

-- 6. Exportação padronizada dos CSVs finais (sem sufixo _p5)
COPY dw.alvo_dia_filial_turno TO '/content/dados_sql/alvo_dia_filial_turno.csv' (HEADER, DELIMITER ',');
COPY dw.vw_compras_ruptura TO '/content/dados_sql/compras_ruptura.csv' (HEADER, DELIMITER ',');
COPY dw.vw_estoque_validade TO '/content/dados_sql/estoque_validade.csv' (HEADER, DELIMITER ',');
COPY dw.vw_cardapios_faturamento TO '/content/dados_sql/cardapios_faturamento.csv' (HEADER, DELIMITER ',');
COPY dw.vw_proteinas_perda TO '/content/dados_sql/proteinas_perda.csv' (HEADER, DELIMITER ',');
COPY dw.vw_termometria_conformidade TO '/content/dados_sql/termometria_conformidade.csv' (HEADER, DELIMITER ',');
