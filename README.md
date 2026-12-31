# Prato Certo

### Onde o dinheiro escorre na cozinha? Análise de CMV e desperdício no GastroCore ERP

*Projeto Integrador APONTI · Desafio de Análise de Dados do CESIC*

---

> **Em uma frase:** transformar os registros isolados de compras, estoque, consumo, faturamento, termometria e descarte de uma operação de alimentação coletiva em um diagnóstico que mostra **onde, por que e com qual insumo** o CMV estoura, o desperdício passa do limite e há risco de ruptura.

---

## Sumário

1. [O problema](#1-o-problema)
2. [Como o projeto está organizado](#2-como-o-projeto-está-organizado)
3. [Tratamento e reorganização dos dados](#3-tratamento-e-reorganização-dos-dados)
4. [Por onde agir primeiro](#4-por-onde-agir-primeiro)
5. [Decisões técnicas](#5-decisões-técnicas)
6. [Estrutura do repositório](#6-estrutura-do-repositório)
7. [Como reproduzir](#7-como-reproduzir)
8. [Dados de entrada (base tratada)](#8-dados-de-entrada-base-tratada)
9. [Limitações e cuidados](#9-limitações-e-cuidados)
10. [Equipe](#10-equipe)

---

## 1. O problema

O GastroCore ERP registra compras, estoque, consumo, cardápios, aferições térmicas e descartes de uma operação de alimentação coletiva. Quando essas fontes ficam isoladas, a gestão enxerga o sintoma (CMV elevado, perdas ou ruptura), mas não consegue cruzar **onde**, **por quê** e **com qual insumo** o problema acontece.

**Pergunta principal.** Quais padrões de consumo, cardápios, compras e tipologias de cozinha mais geram distorção no CMV e descarte excessivo, separando *sobra limpa* de *resto-ingesto*?

**Variável-alvo: `dia_nao_conforme`**, no grão *dia × filial × turno*:

| Condição | Valor |
|---|---|
| Resto-ingesto **> 35 g por comensal** ou desvio de CMV **> 10%** do orçado | **1** (não conforme) |
| Caso contrário | **0** |

**Metas do CESIC**

| Indicador | Meta |
|---|---|
| Margem bruta operacional | acima de 25% |
| Resto-ingesto por comensal | abaixo de 35 g |
| Desvio de CMV sobre o teto orçado | até 10% |

> As análises medem **associação, não causa.**

---

## 2. Como o projeto está organizado

Seis entregas encadeadas, na ordem do CRISP-DM: entender o negócio, conhecer os dados, prepará-los, explorá-los e comunicar o resultado.

```text
02_dados_brutos (Excel / CSVs)
        |
        v
01_entendimento_negocio ---> 03_preparacao_dados ---> 04_modelagem_sql
(problema, alvo, hipót.)      (notebooks, Medallion,     (integração, regras,
                                fato/dimensão CSV)         alvo)
                                          |
                          +---------------+---------------+
                          v                               v
              05_analise_exploratoria             06_dashboards_bi
              (EDA, planilhas de apoio)           (Power BI, DAX)
```

| Etapa | Pasta | Ferramentas | O que entrega | Peso |
| :--- | :--- | :--- | :--- | :---: |
| **E1** Negócio | `01_entendimento_negocio/` | Documento | Problema, perguntas, indicadores, alvo e hipóteses | 10% |
| **E2** Coleta e apoio | `02_dados_brutos/` | Excel | Bases de entrada e explorações iniciais | 10% |
| **E3** Preparação e ETL | `03_preparacao_dados/` | Python (Colab), Pandas | Pipeline consolidado (Quality Gate / Medallion), notebooks e tabelas `fato_*` / `dim_*` | 25% |
| **E4** Modelagem | `04_modelagem_sql/` | DuckDB / SQL | Consultas comentadas, integração das fontes, cálculo do CMV e criação do alvo | 15% |
| **E5** EDA | `05_analise_exploratoria/` | Python, Excel | Relatório com gráficos comentados, hipóteses avaliadas e limitações | 20% |
| **E6** Power BI | `06_dashboards_bi/` | Power BI | Dashboard com filtros por filial e período, medidas DAX e apresentação | 20% |
---

## 3. Tratamento e reorganização dos dados

O tratamento inicial a partir de `Planilhas Gastrocore1.xlsx` removeu a aba vazia `Tabela dinâmica `, padronizou `Desperdicio_rdc216`, aplicou filtros/cabeçalho congelado e ordenou as abas em **Resumo → Dimensão → Compras/Estoque (P5) → Operação → Documentação**.

| Ordem | Aba | Linhas | Duplicadas removidas | Principais ajustes |
| :---: | :--- | :---: | :---: | :--- |
| 1 | `Resumo_Tratamento` | 8 | — | Log executivo com contagem antes/depois e ações por aba |
| 2 | `Filiais_pe` | 5 | 0 | `trim` em campos textuais; sem nulos ou duplicadas |
| 3 | `Requisicoes_compras` | 436 | 2 | Unidades padronizadas (`kg`, `gl`, `UND`, `GL` → `KG`/`UN`), `qtd_pendente` negativa corrigida, `data_validade` nula mantida para auditoria e coluna `alerta_ruptura` |
| 4 | `Estoque_lotes` | 130 | 0 | Unidades padronizadas, `saldo_lote` negativo ajustado para `0` e coluna `alerta_vencido` (`dias_para_vencer < 0`) |
| 5 | `Processamento_proteinas` | 436 | 2 | Negativos em perdas/aparas convertidos para absoluto; fornecedor/lote nulos preenchidos com `NAO_INFORMADO` |
| 6 | `Consumo_cmv` | 8.640 | 4 | `qtd_real_kg` negativa convertida para absoluto; sem nulos |
| 7 | `Cardapios_faturamento` | 2.160 | 2 | `custo_total_realizado_reais` negativo corrigido; 1 nulo preservado |
| 8 | `Desperdicio_rdc216` | 4.860 | 4 | `peso_kg` negativo corrigido; nulos em `temp_afericao_celsius` preservados (descartes sem aferição) |
| 9 | `Termometria_rdc216` | 4.140 | 3 | `tempo_rota_min` negativo corrigido; temperaturas negativas preservadas (cadeia fria); nulos preservados |
| 10 | `Mapa_de_colunas` | 69 | 0 | Documentação de referência das colunas |
---

## 4. Por onde agir primeiro

- **Prioridade 1 — Proteínas e rendimento (FC):** auditar desvios entre fator de correção teórico e real, especialmente em cortes de maior impacto financeiro.
- **Prioridade 2 — Cadeia térmica e desperdício:** monitorar desvios de temperatura, sobra limpa e resto-ingesto por turno e filial.
- **Prioridade 3 — Compras e ruptura (P5):** acompanhar `alerta_ruptura`, pendências de entrega e lotes próximos/acima do vencimento (`alerta_vencido`).
- **Prioridade 4 — Governança de chaves:** manter integridade referencial entre `id_filial`, `codigo_erp_unidade` e `unidade_codigo`.

---

## 5. Decisões técnicas

| # | Decisão | Motivo |
|---|---|---|
| 1 | Junções priorizando chaves estruturadas (`id_filial`, `codigo_erp_unidade` / `unidade_codigo` e data) | Evita falhas por variações de grafia no nome da filial |
| 2 | Preservar temperaturas negativas em `Termometria_rdc216` | Refrigeração e congelamento legítimos não são erro de sinal |
| 3 | Preservar nulos de aferição térmica em `Desperdicio_rdc216` quando aplicável | Evita imputação artificial em descartes sem medição |
| 4 | Criar flags operacionais (`alerta_ruptura`, `alerta_vencido`) em vez de excluir alertas reais | Mantém rastreabilidade para compras e vigilância sanitária |
| 5 | A base modelável não contém resto-ingesto, desvio de CMV nem custo do desperdício | Evita vazamento do alvo |
| 6 | Separar auditoria bruta da camada tratada | Garante reprodutibilidade e conferência entre sprints |

---

prato-certo/
├── 01_entendimento_negocio/               # Escopo, regras de negócio, hipóteses e metas
├── 02_dados_brutos/                       # Bases originais e explorações iniciais
├── 03_preparacao_dados/
│   ├── notebooks/                         # Pipeline consolidado, ETL em Colab e integração
│   └── dados_tratados/                    # Tabelas fato e dimensão em CSV (esquema estrela)
├── 04_modelagem_sql/                      # Consultas, views e regras de negócio em SQL
├── 05_analise_exploratoria/
│   └── excel/                             # Planilhas auxiliares de exploração (consumo/proteínas)
├── 06_dashboards_bi/                      # Arquivos do Power BI (.pbix), DAX e prints
├── docs/                                  # Relatórios finais (PDF, DOCX/XLSX de apoio)
└── README.md

---

## 7. Como reproduzir

1. Confira os arquivos de entrada em `02_dados_brutos/`.
2. Execute o pipeline consolidado e os notebooks de ETL em `03_preparacao_dados/notebooks/` para gerar/validar as tabelas em `03_preparacao_dados/dados_tratados/` (e, se aplicável, o recorte `gastrocore_requisicoes_compras_tratado.csv` para a frente P5).
3. Rode as consultas/regras em `04_modelagem_sql/` e valide o diagnóstico em `05_analise_exploratoria/` antes de atualizar o painel em `06_dashboards_bi/`.
4. Consulte os consolidados finais em `docs/`.

## 8. Dados de entrada (base tratada)

| Aba / Fonte | Linhas | Colunas | Período de referência | Conteúdo |
| :--- | :---: | :---: | :--- | :--- |
| `Filiais_pe` | 5 | 15 | n/a | Cadastro e parâmetros das filiais em PE |
| `Requisicoes_compras` | 436 | 20 | 2026-06-18 a 2026-12-14 | Requisições, saldos, pendências, valores e `alerta_ruptura` |
| `Estoque_lotes` | 130 | 19 | 2026-11-15 a 2026-12-04 | Lotes, validade, saldos e `alerta_vencido` |
| `Processamento_proteinas` | 436 | 19 | 2026-06-18 a 2026-12-14 | Perdas, aparas e fator de correção por proteína |
| `Consumo_cmv` | 8.640 | 21 | 2026-06-18 a 2026-12-14 | CMV orçado × realizado, desvios e curva ABC |
| `Cardapios_faturamento` | 2.160 | 22 | 2026-06-18 a 2026-12-14 | Cardápios, pax, faturamento e margem |
| `Desperdicio_rdc216` | 4.860 | 20 | 2026-06-18 a 2026-12-14 | Descarte, sobra limpa, resto-ingesto e RDC 216 |
| `Termometria_rdc216` | 4.140 | 15 | 2026-06-18 a 2026-12-14 | Aferições térmicas e conformidade |

---

## 9. Limitações e cuidados

- **Registros nulos residuais:** campos como `data_validade` em compras (2 linhas) e `temp_afericao_celsius` em desperdício/termometria exigem validação operacional antes de regras automáticas.
- **Motivos autodeclarados:** justificativas de desvio e descarte dependem de auditoria de processo.
- **Dados sintéticos:** se utilizados em testes de volume ou previsão, devem ficar rotulados e separados dos achados reais.

---

## 10. Equipe

| Frente | Responsáveis |
|---|---|
| Modelo de negócio | Vivianne |
| Excel e SQL | Enderson e Patrícia |
| Python e EDA | Fernando e Yasmin |
| Perguntas e Power BI | Vivianne e Yasmin |

---

*Projeto Integrador APONTI · CESIC Tecnologias · GastroCore ERP · Recife, PE*
