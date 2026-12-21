-- ==============================================================================
-- ANALYTICS GOLD · ARQUITETURA MEDALLION & STAR SCHEMA (POSTGRESQL 16)
-- Projeto Integrador APONTI / CESIC Tecnologias — GastroCore ERP (Bondegusto)
-- Escopo: Schema `analytics.*` pronto para conectar Metabase / Power BI / Streamlit
--         exclusivamente a camada Gold (conforme Briefing de Sprint — Trilha 3).
-- Pré-requisito: CSVs da camada Silver (dados_tratados/*.csv gerados nos NB 01–09).
-- ==============================================================================

CREATE SCHEMA IF NOT EXISTS analytics;

-- ==============================================================================
-- 1. TABELAS SILVER / STAGING (ESPELHO EXATO DOS CSVs TRATADOS NOS NB 01–08)
-- ==============================================================================
DROP TABLE IF EXISTS analytics.stg_filial CASCADE;
CREATE TABLE analytics.stg_filial (
    id_filial                  INTEGER PRIMARY KEY,
    sigla_filial               TEXT NOT NULL UNIQUE,
    codigo_unidade             TEXT NOT NULL UNIQUE,
    nome_unidade               TEXT NOT NULL,
    cidade                     TEXT NOT NULL,
    uf                         CHAR(2) NOT NULL,
    regiao                     TEXT NOT NULL,
    tipologia                  TEXT NOT NULL CHECK (tipologia IN ('industrial', 'hospitalar', 'escolar')),
    tipo_operacao              TEXT NOT NULL,
    papel_operacional          TEXT NOT NULL,
    codigo_erp_unidade         TEXT NOT NULL,
    capacidade_refeicoes_dia   INTEGER NOT NULL CHECK (capacidade_refeicoes_dia > 0),
    meta_cmv_percentual        NUMERIC(5,2) NOT NULL,
    meta_cmv_fracao            NUMERIC(6,4) NOT NULL,
    preco_contrato_pax_reais   NUMERIC(10,2) NOT NULL,
    recebe_transporte_hotbox   BOOLEAN NOT NULL,
    status_operacional         TEXT NOT NULL,
    responsavel_nome           TEXT NOT NULL,
    responsavel_crn            TEXT NOT NULL
);

DROP TABLE IF EXISTS analytics.stg_cardapio CASCADE;
CREATE TABLE analytics.stg_cardapio (
    chave_dft                    TEXT PRIMARY KEY,
    id_cardapio                  INTEGER NOT NULL UNIQUE,
    data                         DATE NOT NULL,
    dia_semana                   TEXT NOT NULL,
    mes                          CHAR(7) NOT NULL,
    semana_iso                   INTEGER NOT NULL,
    fim_de_semana                BOOLEAN NOT NULL,
    id_filial                    INTEGER NOT NULL REFERENCES analytics.stg_filial(id_filial),
    sigla_filial                 TEXT NOT NULL,
    codigo_erp_unidade           TEXT NOT NULL,
    segmento_uan                 TEXT NOT NULL,
    turno                        TEXT NOT NULL CHECK (turno IN ('almoco', 'jantar', 'ceia')),
    prato_principal              TEXT NOT NULL,
    proteina_prato               TEXT NOT NULL,
    guarnicao                    TEXT NOT NULL,
    salada                       TEXT NOT NULL,
    sobremesa                    TEXT NOT NULL,
    pax_previsto                 INTEGER NOT NULL CHECK (pax_previsto > 0),
    pax_servido                  INTEGER NOT NULL CHECK (pax_servido > 0),
    erro_pax                     INTEGER NOT NULL,
    erro_pax_pct                 NUMERIC(6,2) NOT NULL,
    preco_contrato_pax_reais     NUMERIC(10,2) NOT NULL,
    faturamento_previsto_reais   NUMERIC(12,2) NOT NULL,
    faturamento_real_reais       NUMERIC(12,2) NOT NULL,
    custo_total_realizado_reais  NUMERIC(12,2) NOT NULL,
    cmv_pct_calc                 NUMERIC(6,2) NOT NULL,
    margem_pct_calc              NUMERIC(6,2) NOT NULL,
    cmv_por_pax                  NUMERIC(8,3) NOT NULL,
    meta_cmv_percentual          NUMERIC(5,2) NOT NULL,
    desvio_cmv_meta_pp           NUMERIC(6,2) NOT NULL,
    acima_meta_cmv_filial        BOOLEAN NOT NULL,
    margem_abaixo_25             BOOLEAN NOT NULL,
    semaforo_cmv                 TEXT NOT NULL,
    semaforo_margem              TEXT NOT NULL,
    recebe_transporte_hotbox     BOOLEAN NOT NULL,
    subgrupo_pequeno             BOOLEAN NOT NULL,
    flag_pax_corrigido           BOOLEAN NOT NULL,
    pax_servido_original         NUMERIC(10,2),
    flag_custo_corrigido         BOOLEAN NOT NULL,
    custo_total_original         NUMERIC(12,2)
);

DROP TABLE IF EXISTS analytics.stg_consumo_cmv CASCADE;
CREATE TABLE analytics.stg_consumo_cmv (
    id_consumo                 INTEGER PRIMARY KEY,
    chave_dft                  TEXT NOT NULL REFERENCES analytics.stg_cardapio(chave_dft),
    data                       DATE NOT NULL,
    mes                        CHAR(7) NOT NULL,
    id_filial                  INTEGER NOT NULL REFERENCES analytics.stg_filial(id_filial),
    sigla_filial               TEXT NOT NULL,
    codigo_erp_unidade         TEXT NOT NULL,
    tipologia                  TEXT NOT NULL,
    turno                      TEXT NOT NULL CHECK (turno IN ('almoco', 'jantar', 'ceia')),
    recebe_transporte_hotbox   BOOLEAN NOT NULL,
    categoria_insumo           TEXT NOT NULL,
    is_proteina                BOOLEAN NOT NULL,
    nome_insumo                TEXT NOT NULL,
    qtd_prevista_kg            NUMERIC(10,2) NOT NULL CHECK (qtd_prevista_kg > 0),
    qtd_real_kg                NUMERIC(10,2) NOT NULL CHECK (qtd_real_kg > 0),
    excesso_qtd_kg             NUMERIC(10,2) NOT NULL,
    custo_unitario_kg          NUMERIC(10,2) NOT NULL CHECK (custo_unitario_kg > 0),
    cmv_orcado_reais           NUMERIC(12,2) NOT NULL,
    cmv_realizado_reais        NUMERIC(12,2) NOT NULL,
    desvio_cmv_reais_calc      NUMERIC(12,2) NOT NULL,
    desvio_cmv_pct_calc        NUMERIC(6,2) NOT NULL,
    desvio_insumo_gt_10pct     BOOLEAN NOT NULL,
    fator_correcao_teorico     NUMERIC(6,3) NOT NULL CHECK (fator_correcao_teorico >= 1.0),
    fator_correcao_real        NUMERIC(6,3) NOT NULL CHECK (fator_correcao_real >= 1.0),
    desvio_fc_abs              NUMERIC(6,3) NOT NULL,
    desvio_fc_pct              NUMERIC(6,2) NOT NULL,
    classificacao_abc_fonte    TEXT NOT NULL,
    classe_abc_cmv_real        TEXT NOT NULL,
    classe_abc_desvio          TEXT NOT NULL,
    motivo_desvio              TEXT NOT NULL,
    faturamento_turno_reais    NUMERIC(12,2) NOT NULL,
    cmv_percentual_realizado   NUMERIC(6,2) NOT NULL,
    meta_cmv_percentual        NUMERIC(5,2) NOT NULL,
    flag_turno_corrigido       BOOLEAN NOT NULL,
    flag_abc_fonte_corrigida   BOOLEAN NOT NULL,
    flag_custo_unit_corrigido  BOOLEAN NOT NULL,
    flag_qtd_corrigida         BOOLEAN NOT NULL,
    flag_fc_corrigido          BOOLEAN NOT NULL,
    custo_unitario_original    NUMERIC(10,2),
    qtd_real_original          NUMERIC(10,2),
    fc_real_original           NUMERIC(6,3)
);

DROP TABLE IF EXISTS analytics.stg_desperdicio CASCADE;
CREATE TABLE analytics.stg_desperdicio (
    id_registro                  INTEGER PRIMARY KEY,
    chave_dft                    TEXT NOT NULL REFERENCES analytics.stg_cardapio(chave_dft),
    data                         DATE NOT NULL,
    mes                          CHAR(7) NOT NULL,
    id_filial                    INTEGER NOT NULL REFERENCES analytics.stg_filial(id_filial),
    sigla_filial                 TEXT NOT NULL,
    codigo_erp_unidade           TEXT NOT NULL,
    tipologia                    TEXT NOT NULL,
    turno                        TEXT NOT NULL CHECK (turno IN ('almoco', 'jantar', 'ceia')),
    tipo_descarte                TEXT NOT NULL CHECK (tipo_descarte IN ('resto_ingesto', 'sobra_limpa', 'pre_preparo')),
    tipo_descarte_orig           TEXT NOT NULL,
    grupo_alimentar              TEXT NOT NULL,
    nome_prato                   TEXT NOT NULL,
    peso_kg                      NUMERIC(10,2) NOT NULL CHECK (peso_kg > 0),
    qtd_cubas_gn                 INTEGER NOT NULL CHECK (qtd_cubas_gn > 0),
    peso_por_cuba_kg             NUMERIC(8,2) NOT NULL,
    custo_estimado_reais         NUMERIC(12,2) NOT NULL CHECK (custo_estimado_reais >= 0),
    refeicoes_produzidas_pax     INTEGER NOT NULL,
    refeicoes_servidas_pax       INTEGER NOT NULL CHECK (refeicoes_servidas_pax > 0),
    resto_ingesta_g_pax_calc     NUMERIC(8,2) NOT NULL,
    acima_35g_pax                BOOLEAN NOT NULL,
    z_score_global               NUMERIC(8,3),
    anomalia_z_global            BOOLEAN NOT NULL,
    z_score_por_turno            NUMERIC(8,3),
    anomalia_z_por_turno         BOOLEAN NOT NULL,
    temp_afericao_celsius        NUMERIC(6,2),
    status_sanitario             TEXT NOT NULL,
    houve_transporte             BOOLEAN NOT NULL,
    causa_padronizada            TEXT NOT NULL,
    motivo_declarado             TEXT NOT NULL,
    flag_turno_corrigido         BOOLEAN NOT NULL,
    flag_pax_corrigido           BOOLEAN NOT NULL,
    flag_peso_corrigido          BOOLEAN NOT NULL,
    flag_custo_corrigido         BOOLEAN NOT NULL,
    flag_temp_corrigida          BOOLEAN NOT NULL,
    flag_temp_invalida           BOOLEAN NOT NULL,
    peso_kg_original             NUMERIC(10,2),
    temp_original                NUMERIC(8,2),
    custo_estimado_original      NUMERIC(12,2),
    refeicoes_servidas_original  NUMERIC(10,2)
);

DROP TABLE IF EXISTS analytics.stg_termometria CASCADE;
CREATE TABLE analytics.stg_termometria (
    id_afericao                        INTEGER PRIMARY KEY,
    chave_dft                          TEXT NOT NULL REFERENCES analytics.stg_cardapio(chave_dft),
    data                               DATE NOT NULL,
    mes                                CHAR(7) NOT NULL,
    hora_afericao                      TEXT NOT NULL,
    timestamp_afericao                 TIMESTAMP NOT NULL,
    id_filial                          INTEGER NOT NULL REFERENCES analytics.stg_filial(id_filial),
    sigla_filial                       TEXT NOT NULL,
    codigo_erp_unidade                 TEXT NOT NULL,
    tipologia                          TEXT NOT NULL,
    turno                              TEXT NOT NULL,
    equipamento                        TEXT NOT NULL,
    cadeia_termica                     TEXT NOT NULL CHECK (cadeia_termica IN ('quente', 'frio')),
    papel_hotbox                       TEXT NOT NULL,
    houve_transporte                   BOOLEAN NOT NULL,
    tempo_rota_min                     NUMERIC(6,1),
    rota_gt_40min                      BOOLEAN NOT NULL,
    temperatura_celsius                NUMERIC(6,2),
    limite_referencia                  TEXT NOT NULL,
    limite_numerico_c                  NUMERIC(6,2) NOT NULL,
    folga_termica_c                    NUMERIC(6,2),
    conforme_rdc216                    BOOLEAN NOT NULL,
    conforme_rdc216_auditado           BOOLEAN,
    acao_corretiva                     TEXT NOT NULL,
    flag_temp_corrigida                BOOLEAN NOT NULL,
    flag_temp_invalida_ou_ausente      BOOLEAN NOT NULL,
    flag_tempo_rota_invalido           BOOLEAN NOT NULL,
    flag_inconsistencia_conforme_acao  BOOLEAN NOT NULL,
    temp_original                      NUMERIC(8,2),
    tempo_rota_original                NUMERIC(6,1)
);

DROP TABLE IF EXISTS analytics.stg_processamento_proteinas CASCADE;
CREATE TABLE analytics.stg_processamento_proteinas (
    id_processamento          TEXT PRIMARY KEY,
    chave_dft                 TEXT NOT NULL REFERENCES analytics.stg_cardapio(chave_dft),
    data                      DATE NOT NULL,
    mes                       CHAR(7) NOT NULL,
    id_filial                 INTEGER NOT NULL REFERENCES analytics.stg_filial(id_filial),
    sigla_filial              TEXT NOT NULL,
    unidade_codigo            TEXT NOT NULL,
    tipologia                 TEXT NOT NULL,
    turno                     TEXT NOT NULL,
    tipo_proteina             TEXT NOT NULL,
    nome_proteina             TEXT NOT NULL,
    fornecedor                TEXT NOT NULL,
    lote                      TEXT NOT NULL,
    peso_bruto_kg             NUMERIC(10,2) NOT NULL,
    peso_pos_descong_kg       NUMERIC(10,2) NOT NULL,
    perda_degelo_kg           NUMERIC(10,2) NOT NULL,
    perda_degelo_pct          NUMERIC(6,2) NOT NULL,
    apara_kg                  NUMERIC(10,2) NOT NULL,
    rejeito_kg                NUMERIC(10,2) NOT NULL,
    peso_limpo_kg             NUMERIC(10,2) NOT NULL,
    perda_total_kg_calc       NUMERIC(10,2) NOT NULL,
    perda_pct_calc            NUMERIC(6,2) NOT NULL,
    fator_correcao_calc       NUMERIC(6,2) NOT NULL CHECK (fator_correcao_calc >= 1.0),
    limite_perda_pct          NUMERIC(6,2) NOT NULL,
    excesso_perda_pp          NUMERIC(6,2) NOT NULL,
    acima_limite_perda        BOOLEAN NOT NULL,
    status_perda_auditado     TEXT NOT NULL,
    status_perda_orig         TEXT NOT NULL,
    flag_apara_corrigida      BOOLEAN NOT NULL,
    flag_balanco_recalculado  BOOLEAN NOT NULL,
    flag_fornecedor_imputado  BOOLEAN NOT NULL,
    flag_lote_ausente         BOOLEAN NOT NULL,
    apara_kg_original         NUMERIC(10,2),
    peso_limpo_original       NUMERIC(10,2),
    fc_real_original          NUMERIC(6,2)
);

DROP TABLE IF EXISTS analytics.stg_estoque_lotes CASCADE;
CREATE TABLE analytics.stg_estoque_lotes (
    id_lote                          TEXT PRIMARY KEY,
    id_filial                        INTEGER NOT NULL REFERENCES analytics.stg_filial(id_filial),
    sigla_filial                     TEXT NOT NULL,
    codigo_erp_unidade               TEXT NOT NULL,
    tipologia                        TEXT NOT NULL,
    categoria_item                   TEXT NOT NULL,
    nome_item                        TEXT NOT NULL,
    unidade_medida                   TEXT NOT NULL CHECK (unidade_medida IN ('KG', 'UN', 'GL')),
    capacidade_embalagem_desc        TEXT NOT NULL,
    lote                             TEXT NOT NULL UNIQUE,
    fornecedor                       TEXT NOT NULL,
    data_recebimento                 DATE NOT NULL,
    data_validade                    DATE NOT NULL,
    dias_para_vencer                 INTEGER NOT NULL,
    dias_para_vencer_calc            INTEGER NOT NULL,
    saldo_lote                       NUMERIC(10,2) NOT NULL CHECK (saldo_lote > 0),
    estoque_minimo                   NUMERIC(10,2) NOT NULL,
    custo_unitario_reais             NUMERIC(10,2) NOT NULL,
    valor_total_lote_reais           NUMERIC(12,2) NOT NULL,
    valor_estoque_valido_reais       NUMERIC(12,2) NOT NULL,
    valor_estoque_vencido_reais      NUMERIC(12,2) NOT NULL,
    estoque_vencido                  BOOLEAN NOT NULL,
    estoque_vencendo_7d              BOOLEAN NOT NULL,
    estoque_abaixo_minimo            BOOLEAN NOT NULL,
    status_estoque                   TEXT NOT NULL,
    status_estoque_auditado          TEXT NOT NULL,
    flag_saldo_corrigido             BOOLEAN NOT NULL,
    flag_validade_antes_recebimento  BOOLEAN NOT NULL,
    flag_alerta_embalagem_preco      BOOLEAN NOT NULL,
    saldo_lote_original              NUMERIC(10,2),
    unidade_medida_original          TEXT NOT NULL
);

DROP TABLE IF EXISTS analytics.stg_requisicoes_compras CASCADE;
CREATE TABLE analytics.stg_requisicoes_compras (
    id_requisicao                     TEXT PRIMARY KEY,
    chave_dft                         TEXT,
    data_solicitacao                  DATE NOT NULL,
    mes                               CHAR(7) NOT NULL,
    id_filial                         INTEGER NOT NULL REFERENCES analytics.stg_filial(id_filial),
    sigla_filial                      TEXT NOT NULL,
    unidade_codigo                    TEXT NOT NULL,
    tipologia                         TEXT NOT NULL,
    turno                             TEXT NOT NULL,
    tipo_movimento                    TEXT NOT NULL,
    categoria_item                    TEXT NOT NULL,
    nome_item                         TEXT NOT NULL,
    unidade_medida                    TEXT NOT NULL,
    capacidade_embalagem_desc         TEXT NOT NULL,
    lote                              TEXT NOT NULL UNIQUE,
    data_validade                     DATE,
    dias_validade_na_solicitacao      NUMERIC(8,1),
    saldo_estoque                     NUMERIC(10,2) NOT NULL,
    estoque_minimo                    NUMERIC(10,2) NOT NULL,
    abaixo_estoque_minimo             BOOLEAN NOT NULL,
    qtd_solicitada                    NUMERIC(10,2) NOT NULL,
    qtd_entregue                      NUMERIC(10,2) NOT NULL,
    qtd_pendente                      NUMERIC(10,2) NOT NULL,
    qtd_pendente_ruptura              NUMERIC(10,2) NOT NULL,
    qtd_excedente_entrega             NUMERIC(10,2) NOT NULL,
    taxa_atendimento_pct              NUMERIC(6,1) NOT NULL,
    tem_ruptura_parcial_ou_total      BOOLEAN NOT NULL,
    valor_unit_estimado               NUMERIC(10,2) NOT NULL,
    valor_total_estimado              NUMERIC(12,2) NOT NULL,
    flag_entrega_excedente            BOOLEAN NOT NULL,
    flag_validade_ausente             BOOLEAN NOT NULL,
    flag_lote_vencido_na_solicitacao  BOOLEAN NOT NULL,
    flag_unidade_divergente_item      BOOLEAN NOT NULL,
    flag_embalagem_divergente_item    BOOLEAN NOT NULL,
    unidade_medida_original           TEXT NOT NULL,
    categoria_item_original           TEXT NOT NULL
);

/* ------------------------------------------------------------------------------
   CARGA VIA PSQL (executar no container Postgres Docker após montar dados_tratados/):
   ------------------------------------------------------------------------------
   \copy analytics.stg_filial FROM 'dados_tratados/dim_filial.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
   \copy analytics.stg_cardapio FROM 'dados_tratados/fato_cardapio.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
   \copy analytics.stg_consumo_cmv FROM 'dados_tratados/fato_consumo_cmv.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
   \copy analytics.stg_desperdicio FROM 'dados_tratados/fato_desperdicio.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
   \copy analytics.stg_termometria FROM 'dados_tratados/fato_termometria.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
   \copy analytics.stg_processamento_proteinas FROM 'dados_tratados/fato_processamento_proteinas.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
   \copy analytics.stg_estoque_lotes FROM 'dados_tratados/dim_estoque_lotes.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
   \copy analytics.stg_requisicoes_compras FROM 'dados_tratados/fato_requisicoes_compras.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8');
*/


-- ==============================================================================
-- 2. STAR SCHEMA DIMENSIONAL (CONFORME SPRINT 2 DO BRIEFING APONTI)
-- Dimensões: dim_unidade, dim_receita, dim_tempo, dim_insumo
-- Fatos:     fato_cmv, fato_desperdicio, fato_termometria, fato_kardex_suprimentos
-- ==============================================================================

CREATE OR REPLACE VIEW analytics.dim_unidade AS
SELECT
    id_filial AS sk_unidade,
    sigla_filial,
    codigo_unidade,
    nome_unidade,
    cidade,
    uf,
    regiao,
    tipologia,
    papel_operacional,
    codigo_erp_unidade,
    capacidade_refeicoes_dia,
    meta_cmv_percentual,
    preco_contrato_pax_reais,
    recebe_transporte_hotbox,
    responsavel_nome,
    responsavel_crn
FROM analytics.stg_filial;

CREATE OR REPLACE VIEW analytics.dim_tempo AS
SELECT DISTINCT
    data AS sk_data,
    EXTRACT(YEAR FROM data)::INTEGER AS ano,
    EXTRACT(MONTH FROM data)::INTEGER AS mes_num,
    mes AS ano_mes,
    semana_iso,
    dia_semana,
    fim_de_semana
FROM analytics.stg_cardapio
ORDER BY data;

CREATE OR REPLACE VIEW analytics.dim_receita AS
SELECT
    DENSE_RANK() OVER (ORDER BY prato_principal) AS sk_receita,
    prato_principal,
    proteina_prato,
    MIN(guarnicao) AS guarnicao_padrao,
    MIN(salada) AS salada_padrao,
    MIN(sobremesa) AS sobremesa_padrao
FROM analytics.stg_cardapio
GROUP BY prato_principal, proteina_prato;

CREATE OR REPLACE VIEW analytics.dim_insumo AS
SELECT
    DENSE_RANK() OVER (ORDER BY nome_insumo) AS sk_insumo,
    nome_insumo,
    categoria_insumo,
    is_proteina,
    ROUND(AVG(custo_unitario_kg), 2) AS custo_unitario_padrao_kg,
    ROUND(AVG(fator_correcao_teorico), 3) AS fc_teorico_padrao,
    MAX(classificacao_abc_fonte) AS classe_abc_erp
FROM analytics.stg_consumo_cmv
GROUP BY nome_insumo, categoria_insumo, is_proteina;

CREATE OR REPLACE VIEW analytics.fato_cmv AS
SELECT
    c.id_consumo,
    c.chave_dft,
    c.data AS sk_data,
    c.id_filial AS sk_unidade,
    i.sk_insumo,
    c.turno,
    c.qtd_prevista_kg,
    c.qtd_real_kg,
    c.excesso_qtd_kg,
    c.custo_unitario_kg,
    c.cmv_orcado_reais,
    c.cmv_realizado_reais,
    c.desvio_cmv_reais_calc AS desvio_cmv_reais,
    c.desvio_cmv_pct_calc AS desvio_cmv_pct,
    c.fator_correcao_teorico,
    c.fator_correcao_real,
    c.desvio_fc_pct,
    c.motivo_desvio
FROM analytics.stg_consumo_cmv c
JOIN analytics.dim_insumo i ON i.nome_insumo = c.nome_insumo;

CREATE OR REPLACE VIEW analytics.fato_desperdicio AS
SELECT
    d.id_registro,
    d.chave_dft,
    d.data AS sk_data,
    d.id_filial AS sk_unidade,
    r.sk_receita,
    d.turno,
    d.tipo_descarte,
    d.grupo_alimentar,
    d.peso_kg,
    d.qtd_cubas_gn,
    d.custo_estimado_reais,
    d.refeicoes_produzidas_pax,
    d.refeicoes_servidas_pax,
    d.resto_ingesta_g_pax_calc AS resto_ingesto_g_pax,
    d.temp_afericao_celsius,
    d.status_sanitario,
    d.houve_transporte,
    d.causa_padronizada
FROM analytics.stg_desperdicio d
LEFT JOIN analytics.dim_receita r ON r.prato_principal = d.nome_prato;

CREATE OR REPLACE VIEW analytics.fato_termometria AS
SELECT
    id_afericao,
    chave_dft,
    data AS sk_data,
    id_filial AS sk_unidade,
    hora_afericao,
    equipamento,
    cadeia_termica,
    papel_hotbox,
    houve_transporte,
    tempo_rota_min,
    rota_gt_40min,
    temperatura_celsius,
    limite_referencia,
    limite_numerico_c,
    folga_termica_c,
    conforme_rdc216_auditado,
    acao_corretiva
FROM analytics.stg_termometria;

CREATE OR REPLACE VIEW analytics.fato_kardex_suprimentos AS
SELECT
    id_requisicao,
    chave_dft,
    data_solicitacao AS sk_data,
    id_filial AS sk_unidade,
    turno,
    tipo_movimento,
    categoria_item,
    nome_item,
    unidade_medida,
    lote,
    data_validade,
    saldo_estoque,
    estoque_minimo,
    abaixo_estoque_minimo,
    qtd_solicitada,
    qtd_entregue,
    qtd_pendente_ruptura,
    qtd_excedente_entrega,
    taxa_atendimento_pct,
    tem_ruptura_parcial_ou_total,
    valor_total_estimado
FROM analytics.stg_requisicoes_compras;


-- ==============================================================================
-- 3. CAMADA GOLD — VIEWS EXECUTIVAS PARA OS 3 PAINÉIS DO DASHBOARD (BI)
-- Conecte Metabase / Power BI / Streamlit EXCLUSIVAMENTE às views abaixo!
-- ==============================================================================

-- 3.1 GOLD BASE UNIFICADA NO GRÃO DIA × FILIAL × TURNO (Alvo Prato Certo + KPIs APONTI)
CREATE OR REPLACE VIEW analytics.vw_gold_base_turno AS
WITH cmv_t AS (
    SELECT
        chave_dft,
        ROUND(SUM(cmv_orcado_reais), 2) AS cmv_orcado_turno_reais,
        ROUND(SUM(cmv_realizado_reais), 2) AS cmv_real_turno_reais,
        ROUND(SUM(desvio_cmv_reais_calc), 2) AS desvio_cmv_turno_reais,
        ROUND(SUM(desvio_cmv_reais_calc) * 100.0 / NULLIF(SUM(cmv_orcado_reais), 0), 2) AS desvio_cmv_pct_turno,
        ROUND(SUM(CASE WHEN is_proteina THEN desvio_cmv_reais_calc ELSE 0 END), 2) AS desvio_proteinas_reais
    FROM analytics.stg_consumo_cmv
    GROUP BY chave_dft
),
desp_t AS (
    SELECT
        chave_dft,
        ROUND(SUM(CASE WHEN tipo_descarte = 'resto_ingesto' THEN peso_kg ELSE 0 END), 2) AS peso_resto_ingesto_kg,
        ROUND(MAX(CASE WHEN tipo_descarte = 'resto_ingesto' THEN resto_ingesta_g_pax_calc END), 2) AS resto_ingesto_g_pax,
        ROUND(SUM(CASE WHEN tipo_descarte = 'sobra_limpa' THEN peso_kg ELSE 0 END), 2) AS peso_sobra_limpa_kg,
        ROUND(SUM(CASE WHEN tipo_descarte = 'sobra_limpa' THEN custo_estimado_reais ELSE 0 END), 2) AS custo_sobra_limpa_reais,
        MAX(CASE WHEN tipo_descarte = 'sobra_limpa' THEN status_sanitario END) AS status_sanitario_sobra_limpa,
        ROUND(SUM(CASE WHEN tipo_descarte = 'pre_preparo' THEN peso_kg ELSE 0 END), 2) AS peso_pre_preparo_kg,
        ROUND(SUM(CASE WHEN tipo_descarte = 'pre_preparo' THEN custo_estimado_reais ELSE 0 END), 2) AS custo_pre_preparo_reais
    FROM analytics.stg_desperdicio
    GROUP BY chave_dft
)
SELECT
    c.chave_dft,
    c.data,
    c.mes,
    c.dia_semana,
    c.id_filial,
    u.sigla_filial,
    u.nome_unidade,
    u.tipologia,
    u.recebe_transporte_hotbox,
    c.turno,
    c.prato_principal,
    c.proteina_prato,
    c.pax_previsto,
    c.pax_servido,
    c.erro_pax,
    c.erro_pax_pct,
    c.subgrupo_pequeno,
    c.faturamento_real_reais,
    m.cmv_orcado_turno_reais,
    m.cmv_real_turno_reais,
    m.desvio_cmv_turno_reais,
    m.desvio_cmv_pct_turno,
    m.desvio_proteinas_reais,
    ROUND(m.cmv_real_turno_reais * 100.0 / NULLIF(c.faturamento_real_reais, 0), 2) AS cmv_pct_realizado,
    ROUND(100.0 - (m.cmv_real_turno_reais * 100.0 / NULLIF(c.faturamento_real_reais, 0)), 2) AS margem_bruta_pct,
    u.meta_cmv_percentual,
    CASE
        WHEN (m.cmv_real_turno_reais * 100.0 / NULLIF(c.faturamento_real_reais, 0)) <= 32.0 THEN 'saudavel'
        WHEN (m.cmv_real_turno_reais * 100.0 / NULLIF(c.faturamento_real_reais, 0)) <= 36.0 THEN 'atencao'
        ELSE 'critico'
    END AS semaforo_cmv_aponti,
    CASE
        WHEN (100.0 - (m.cmv_real_turno_reais * 100.0 / NULLIF(c.faturamento_real_reais, 0))) > 55.0 THEN 'verde'
        WHEN (100.0 - (m.cmv_real_turno_reais * 100.0 / NULLIF(c.faturamento_real_reais, 0))) >= 30.0 THEN 'ambar'
        ELSE 'vermelho'
    END AS semaforo_margem_aponti,
    d.peso_resto_ingesto_kg,
    d.resto_ingesto_g_pax,
    d.peso_sobra_limpa_kg,
    d.custo_sobra_limpa_reais,
    d.status_sanitario_sobra_limpa,
    d.peso_pre_preparo_kg,
    d.custo_pre_preparo_reais,
    CASE WHEN d.resto_ingesto_g_pax > 35.0 OR m.desvio_cmv_pct_turno > 10.0 THEN 1 ELSE 0 END AS dia_nao_conforme
FROM analytics.stg_cardapio c
JOIN analytics.dim_unidade u ON u.sk_unidade = c.id_filial
JOIN cmv_t m ON m.chave_dft = c.chave_dft
JOIN desp_t d ON d.chave_dft = c.chave_dft;

-- 3.2 PAINEL 1: DIRETORIA BONDEGUSTO (CMV vs meta <= 32%, semáforo margem, prejuízo evitável)
CREATE OR REPLACE VIEW analytics.vw_gold_painel1_diretoria AS
SELECT
    mes,
    sigla_filial,
    nome_unidade,
    tipologia,
    COUNT(*) AS qtd_turnos,
    SUM(pax_servido) AS pax_servido_total,
    ROUND(SUM(faturamento_real_reais), 2) AS faturamento_real_reais,
    ROUND(SUM(cmv_orcado_turno_reais), 2) AS cmv_orcado_reais,
    ROUND(SUM(cmv_real_turno_reais), 2) AS cmv_realizado_reais,
    ROUND(SUM(cmv_real_turno_reais) * 100.0 / NULLIF(SUM(faturamento_real_reais), 0), 2) AS cmv_pct_realizado,
    32.0::NUMERIC(5,2) AS meta_cmv_aponti_pct,
    MAX(meta_cmv_percentual) AS meta_cmv_filial_pct,
    ROUND(100.0 - (SUM(cmv_real_turno_reais) * 100.0 / NULLIF(SUM(faturamento_real_reais), 0)), 2) AS margem_bruta_pct,
    CASE
        WHEN (100.0 - (SUM(cmv_real_turno_reais) * 100.0 / NULLIF(SUM(faturamento_real_reais), 0))) > 55.0 THEN 'verde'
        WHEN (100.0 - (SUM(cmv_real_turno_reais) * 100.0 / NULLIF(SUM(faturamento_real_reais), 0))) >= 30.0 THEN 'ambar'
        ELSE 'vermelho'
    END AS semaforo_margem,
    ROUND(SUM(desvio_cmv_turno_reais), 2) AS desvio_cmv_reais,
    ROUND(SUM(custo_sobra_limpa_reais), 2) AS custo_sobra_limpa_reais,
    -- Prejuízo evitável conservador (50% desvio proteínas + 80% risco térmico + 30% sobra superestimativa)
    ROUND(
        SUM(desvio_proteinas_reais) * 0.50
      + SUM(CASE WHEN status_sanitario_sobra_limpa = 'Risco Termico (<60C)' THEN custo_sobra_limpa_reais ELSE 0 END) * 0.80
      + SUM(CASE WHEN status_sanitario_sobra_limpa <> 'Risco Termico (<60C)' THEN custo_sobra_limpa_reais ELSE 0 END) * 0.30,
      2
    ) AS economia_conservadora_reais,
    ROUND(AVG(dia_nao_conforme) * 100.0, 2) AS pct_turnos_nao_conformes
FROM analytics.vw_gold_base_turno
GROUP BY mes, sigla_filial, nome_unidade, tipologia
ORDER BY mes, sigla_filial;

-- 3.3 PAINEL 2: AUDITORIA SANITÁRIA RDC 216 (Cadeia Quente >=60/65C, Fria <=4/5C, Hot Box >40 min)
CREATE OR REPLACE VIEW analytics.vw_gold_painel2_rdc216 AS
SELECT
    t.mes,
    u.sigla_filial,
    u.tipologia,
    t.equipamento,
    t.cadeia_termica,
    t.papel_hotbox,
    t.limite_referencia,
    COUNT(t.conforme_rdc216_auditado) AS leituras_validas,
    SUM(CASE WHEN t.conforme_rdc216_auditado IS TRUE THEN 1 ELSE 0 END) AS leituras_conformes,
    SUM(CASE WHEN t.conforme_rdc216_auditado IS FALSE THEN 1 ELSE 0 END) AS alertas_nao_conformes,
    ROUND(
        SUM(CASE WHEN t.conforme_rdc216_auditado IS TRUE THEN 1 ELSE 0 END) * 100.0
        / NULLIF(COUNT(t.conforme_rdc216_auditado), 0),
        2
    ) AS ic_termico_pct,
    ROUND(AVG(t.temperatura_celsius), 2) AS temp_media_c,
    ROUND(AVG(t.tempo_rota_min), 1) AS rota_media_min,
    SUM(CASE WHEN t.rota_gt_40min THEN 1 ELSE 0 END) AS rotas_acima_40min
FROM analytics.stg_termometria t
JOIN analytics.dim_unidade u ON u.sk_unidade = t.id_filial
GROUP BY t.mes, u.sigla_filial, u.tipologia, t.equipamento, t.cadeia_termica, t.papel_hotbox, t.limite_referencia
ORDER BY t.mes, u.sigla_filial, t.equipamento;

-- 3.4 PAINEL 3A: CURVA ABC 80/15/5 (CMV REALIZADO E DESVIO FINANCEIRO — H2)
CREATE OR REPLACE VIEW analytics.vw_gold_curva_abc AS
WITH agg AS (
    SELECT
        nome_insumo,
        categoria_insumo,
        is_proteina,
        MAX(classificacao_abc_fonte) AS classe_abc_erp,
        ROUND(SUM(cmv_orcado_reais), 2) AS cmv_orcado_reais,
        ROUND(SUM(cmv_realizado_reais), 2) AS cmv_realizado_reais,
        ROUND(SUM(desvio_cmv_reais_calc), 2) AS desvio_cmv_reais,
        ROUND(SUM(desvio_cmv_reais_calc) * 100.0 / NULLIF(SUM(cmv_orcado_reais), 0), 2) AS desvio_cmv_pct,
        ROUND(AVG(fator_correcao_teorico), 2) AS fc_teorico,
        ROUND(AVG(fator_correcao_real), 2) AS fc_real_medio
    FROM analytics.stg_consumo_cmv
    GROUP BY nome_insumo, categoria_insumo, is_proteina
),
pareto AS (
    SELECT
        *,
        ROUND(cmv_realizado_reais * 100.0 / SUM(cmv_realizado_reais) OVER (), 2) AS pct_cmv,
        ROUND(SUM(cmv_realizado_reais) OVER (ORDER BY cmv_realizado_reais DESC ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
              * 100.0 / SUM(cmv_realizado_reais) OVER (), 2) AS acum_cmv_pct,
        ROUND(desvio_cmv_reais * 100.0 / SUM(desvio_cmv_reais) OVER (), 2) AS pct_desvio,
        ROUND(SUM(desvio_cmv_reais) OVER (ORDER BY desvio_cmv_reais DESC ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW)
              * 100.0 / SUM(desvio_cmv_reais) OVER (), 2) AS acum_desvio_pct,
        COALESCE(
            SUM(desvio_cmv_reais) OVER (ORDER BY desvio_cmv_reais DESC ROWS BETWEEN UNBOUNDED PRECEDING AND 1 PRECEDING)
            * 100.0 / SUM(desvio_cmv_reais) OVER (), 0
        ) AS acum_desvio_anterior_pct
    FROM agg
)
SELECT
    ROW_NUMBER() OVER (ORDER BY desvio_cmv_reais DESC) AS ranking_desvio,
    nome_insumo,
    categoria_insumo,
    is_proteina,
    classe_abc_erp,
    CASE
        WHEN acum_desvio_anterior_pct < 80.0 THEN 'A'
        WHEN acum_desvio_anterior_pct < 95.0 THEN 'B'
        ELSE 'C'
    END AS classe_abc_desvio,
    cmv_orcado_reais,
    cmv_realizado_reais,
    desvio_cmv_reais,
    desvio_cmv_pct,
    pct_cmv,
    acum_cmv_pct,
    pct_desvio,
    acum_desvio_pct,
    fc_teorico,
    fc_real_medio
FROM pareto
ORDER BY ranking_desvio;

-- 3.5 PAINEL 3B: DETECTOR DE ANOMALIAS Z-SCORE (> +2 SD, STDDEV_POP NATIVO — H5)
CREATE OR REPLACE VIEW analytics.vw_gold_anomalias_zscore AS
WITH calc AS (
    SELECT
        chave_dft,
        data,
        sigla_filial,
        tipologia,
        turno,
        prato_principal,
        pax_servido,
        peso_resto_ingesto_kg,
        resto_ingesto_g_pax,
        ROUND(
            (resto_ingesto_g_pax - AVG(resto_ingesto_g_pax) OVER ())
            / NULLIF(STDDEV_POP(resto_ingesto_g_pax) OVER (), 0),
            3
        ) AS z_score_global,
        ROUND(
            (resto_ingesto_g_pax - AVG(resto_ingesto_g_pax) OVER (PARTITION BY turno))
            / NULLIF(STDDEV_POP(resto_ingesto_g_pax) OVER (PARTITION BY turno), 0),
            3
        ) AS z_score_por_turno,
        ROUND(peso_resto_ingesto_kg - (pax_servido * 0.035), 2) AS excesso_acima_35g_kg
    FROM analytics.vw_gold_base_turno
)
SELECT
    c.*,
    d.causa_padronizada,
    (c.z_score_global > 2.0) AS alerta_z_global,
    (c.z_score_por_turno > 2.0) AS alerta_z_por_turno
FROM calc c
JOIN analytics.stg_desperdicio d
  ON d.chave_dft = c.chave_dft AND d.tipo_descarte = 'resto_ingesto'
WHERE c.z_score_global > 2.0 OR c.z_score_por_turno > 2.0
ORDER BY c.z_score_global DESC, c.data;

-- 3.6 PAINEL 3C: PREVISÃO SAZONAL SEMANAL DESCONTANDO VENCIDOS (H6)
CREATE OR REPLACE VIEW analytics.vw_gold_previsao_sazonal_h6 AS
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
    FROM analytics.stg_cardapio
    GROUP BY dia_semana
),
dem_dia AS (
    SELECT
        c.id_filial,
        c.sigla_filial,
        m.nome_item_estoque,
        k.dia_semana,
        (COUNT(*)::NUMERIC / d.n_dias_janela)
            * AVG(k.pax_previsto)
            * AVG((c.qtd_prevista_kg / c.fator_correcao_teorico) / k.pax_previsto)
            * AVG(c.fator_correcao_real) AS demanda_dia_calibrada_kg
    FROM analytics.stg_consumo_cmv c
    JOIN mapa_itens m    ON m.nome_insumo = c.nome_insumo
    JOIN analytics.stg_cardapio k ON k.chave_dft = c.chave_dft
    JOIN dias_janela d   ON d.dia_semana = k.dia_semana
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
        ROUND(SUM(CASE WHEN estoque_vencido THEN saldo_lote ELSE 0 END), 2) AS estoque_vencido_kg,
        ROUND(SUM(CASE WHEN NOT estoque_vencido THEN saldo_lote ELSE 0 END), 2) AS estoque_valido_kg,
        MAX(custo_unitario_reais) AS custo_unitario_reais
    FROM analytics.stg_estoque_lotes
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
    GREATEST(0, ROUND(d.demanda_semanal_calibrada_kg - e.estoque_total_contabil_kg, 2)) AS compra_sem_descontar_vencidos_kg,
    GREATEST(0, ROUND(d.demanda_semanal_calibrada_kg - e.estoque_valido_kg, 2)) AS compra_sugerida_h6_kg,
    ROUND(
        GREATEST(0, d.demanda_semanal_calibrada_kg - e.estoque_valido_kg)
      - GREATEST(0, d.demanda_semanal_calibrada_kg - e.estoque_total_contabil_kg),
      2
    ) AS ruptura_evitada_kg,
    ROUND(GREATEST(0, d.demanda_semanal_calibrada_kg - e.estoque_valido_kg) * e.custo_unitario_reais, 2) AS custo_compra_h6_reais
FROM dem_sem d
JOIN est_agg e ON e.id_filial = d.id_filial AND e.nome_item = d.nome_item_estoque
ORDER BY d.id_filial, d.nome_item_estoque;

-- 3.7 PAINEL 3D: DERIVA DE FC E QUEBRA NO AÇOUGUE POR FORNECEDOR (H4)
CREATE OR REPLACE VIEW analytics.vw_gold_acougue_fornecedores AS
SELECT
    tipo_proteina,
    fornecedor,
    COUNT(*) AS qtd_lotes,
    ROUND(SUM(peso_bruto_kg), 1) AS peso_bruto_total_kg,
    ROUND(SUM(perda_degelo_kg), 1) AS perda_degelo_total_kg,
    ROUND(SUM(perda_total_kg_calc), 1) AS perda_total_kg,
    ROUND(SUM(perda_total_kg_calc) * 100.0 / NULLIF(SUM(peso_bruto_kg), 0), 2) AS perda_ponderada_pct,
    ROUND(AVG(fator_correcao_calc), 2) AS fc_real_medio,
    ROUND(AVG(CASE WHEN acima_limite_perda THEN 1.0 ELSE 0.0 END) * 100.0, 2) AS pct_lotes_acima_limite,
    ROUND(SUM(CASE WHEN excesso_perda_pp > 0 THEN peso_bruto_kg * excesso_perda_pp / 100.0 ELSE 0 END), 1) AS excesso_acima_teto_kg
FROM analytics.stg_processamento_proteinas
GROUP BY tipo_proteina, fornecedor
ORDER BY pct_lotes_acima_limite DESC, perda_total_kg DESC;
