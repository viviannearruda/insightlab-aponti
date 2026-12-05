# Prato Certo

### Onde o dinheiro escorre na cozinha? Análise de CMV e desperdício no GastroCore ERP

*Projeto Integrador APONTI · Desafio de Análise de Dados do CESIC*

---

> **Em uma frase:** transformar os registros isolados de compras, consumo e descarte de uma operação de alimentação coletiva em um diagnóstico que mostra **onde, por que e com qual insumo** o CMV estoura e o desperdício passa do limite.

---

## Sumário

1. [O problema](#1-o-problema)
2. [Como o projeto está organizado](#2-como-o-projeto-está-organizado)
3. [O que os dados mostram](#3-o-que-os-dados-mostram)
4. [Por onde agir primeiro](#4-por-onde-agir-primeiro)
5. [Decisões técnicas](#5-decisões-técnicas)
6. [Estrutura do repositório](#6-estrutura-do-repositório)
7. [Como reproduzir](#7-como-reproduzir)
8. [Dados de entrada](#8-dados-de-entrada)
9. [Limitações e cuidados](#9-limitações-e-cuidados)
10. [Equipe](#10-equipe)

---

## 1. O problema

O GastroCore ERP registra tudo o que é comprado e tudo o que vai para o lixo, pesado na balança. Mas esses dados vivem isolados: a diretoria sabe que está perdendo dinheiro (CMV acima do orçado) e jogando comida fora (descarte acima do aceitável), e os relatórios atuais não dizem **onde**, **por quê** nem **com qual ingrediente**.

**Pergunta principal.** Quais padrões de consumo, cardápios e tipologias de cozinha mais geram distorção no CMV e descarte excessivo, separando *sobra limpa* de *resto-ingesto*?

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

```
CSVs originais (dados_brutos)
        |
        v
E1 Negócio ---> E2 Excel ---> E3 SQL ---> E4 Python
(problema,       (exploração,   (integração,  (base analítica
 alvo, hipót.)    qualidade)     alvo)         e modelável)
                                                  |
                                    +-------------+-------------+
                                    v                           v
                                E5 EDA                    E6 Power BI
                          (indicadores, anomalias)     (dashboard executivo)
```

| Etapa | Ferramenta | O que entrega | Peso |
|---|---|---|---|
| **E1** Negócio | Documento | Problema, perguntas, indicadores, alvo e hipóteses | 10% |
| **E2** Excel | Excel | Planilha exploratória, tabelas dinâmicas e aba de problemas de qualidade | 10% |
| **E3** SQL | DuckDB | Consultas comentadas, integração das fontes, cálculo do CMV e criação do alvo | 15% |
| **E4** Python | Pandas | Base analítica, base modelável, dicionário de dados e README | 25% |
| **E5** EDA | Python | Relatório com gráficos comentados, hipóteses avaliadas e limitações | 20% |
| **E6** Power BI | Power BI | Dashboard com filtros por filial e período, medidas DAX e apresentação | 20% |

---

## 3. O que os dados mostram

Resultados do recorte disponível (4 dias, 4 filiais, 20 linhas de CMV).

| Indicador | Resultado |
|---|---|
| CMV orçado × realizado | R$ 102.025,50 × R$ 109.563,35 |
| **Desvio de CMV** | **R$ 7.537,85 (7,4% acima do orçado)** |
| Linhas acima do limite de 10% | 7 de 20 |
| De onde vem o desvio | **Inteiramente do fator de correção (FC):** em 20 de 20 linhas o FC real superou o da ficha técnica |
| Perda média no preparo | de 13,5% (ficha técnica) para 19,4% (real) |
| Concentração | **3 linhas em 20** (alcatra no Recife, acém no Recife, acém em Suape) explicam **51,2%** do desvio |
| Categoria | Proteína bovina concentra **64,6%** do desvio |
| Filiais | Recife concentra o dinheiro (62,9%); Suape é a pior em percentual (8,3%) |
| Resto-ingesto | Suape passa de 35 g/pax em todos os grupos medidos (média de 45,9 g/pax) |
| Alvo `dia_nao_conforme` | 16 combinações dia × filial × turno, 6 não conformes |

**Três leituras que valem para a decisão**

- **A conta fecha, o rendimento não.** Orçado, realizado e desvio batem em todas as linhas e cada insumo tem um único preço. O problema está em *quanto se perde no preparo*, não em erro de cálculo nem em preço.
- **Percentual não é prejuízo.** Hortifruti tem o pior fator de correção, mas pesa pouco no caixa; a proteína bovina, com FC menor, concentra o dinheiro. A prioridade se define em **reais**.
- **Mesmo o que a cozinha chama de "sob controle" desvia.** R$ 1.412 (18,7%) do desvio aparece em linhas declaradas sob controle, o que sugere fichas técnicas otimistas.

---

## 4. Por onde agir primeiro

Hipóteses priorizadas pelo impacto em reais, a validar com um período maior de dados.

| Prioridade | Ação sugerida | Por quê |
|---|---|---|
| 1 | Padronizar o corte manual da alcatra no Recife | Maior linha de desvio: R$ 1.672 (22,2%) |
| 2 | Revisar o fator de correção do acém (Recife e Suape) | O acém soma R$ 2.190,75 nas duas filiais, com causas declaradas diferentes em cada uma |
| 3 | Investigar o processo térmico em Suape | Três das quatro linhas de CMV da filial citam processo térmico; maior resto-ingesto; os dois únicos registros de sobra limpa abaixo de 60 °C |
| 4 | Recalibrar as fichas técnicas | Todas as linhas com FC real acima do teórico |

---

## 5. Decisões técnicas

| # | Decisão | Motivo |
|---|---|---|
| 1 | Junções sempre por `id_filial` e data, nunca pelo nome | O CMV grafa "Satelite" e o cadastro "Satélite" |
| 2 | O desvio de CMV do dia × filial vale para todos os turnos do dia | O arquivo de CMV não tem turno |
| 3 | Dia × filial sem registro de CMV fica **nulo**, não zero | Ausência de registro não é ausência de desvio |
| 4 | Alvo pela regra do roteiro, com a coluna `alvo_completo` marcando os casos em que os dois componentes existem | Não esconder a incerteza |
| 5 | Resto-ingesto em g/pax calculado só a partir das linhas de resto-ingesto | O arquivo grava 0,0 nas linhas de sobra limpa como valor ausente |
| 6 | Curva ABC: classe A até 80%, B até 95%, C acima | Calculada sobre o **desvio** e sobre o **consumo**, lado a lado |
| 7 | Tolerância de R$ 0,01 nas conferências aritméticas | Arredondamento |
| 8 | A base modelável não contém resto-ingesto, desvio de CMV nem custo do desperdício | Evita vazamento do alvo |
| 9 | Fórmulas de sobra limpa e resto-ingesto conforme a literatura de nutrição; a RDC 216 entra como referência sanitária | A RDC não define essas fórmulas |
| 10 | Dados sintéticos, se usados, são rotulados e separados dos achados reais | Integridade analítica |

**Quality Gate de CMV.** Dez regras com três níveis de severidade (bloqueante, alerta, informativo). Resultado: nenhuma regra bloqueante falha; o gate foi validado com erros injetados de propósito (valor adulterado, chave inexistente, FC impossível), e cada erro acionou a regra correta.

---

## 6. Estrutura do repositório

```
prato-certo/
├── dados_brutos/        CSVs originais, nunca editados
├── sql/                 E3_consultas_prato_certo.sql
├── dados_tratados/      saídas do SQL, base_analitica.csv, base_modelavel.csv
├── notebooks/           E3_sql, EDA do CMV, E4_preparacao, E5_eda
├── dashboards/          E6_prato_certo.pbix
├── relatorios/          E1_compreensao_negocio, E2_exploracao.xlsx, relatório de EDA
└── README.md
```

**Saídas da camada SQL** (`dados_tratados/`)

| Arquivo | Conteúdo |
|---|---|
| `E3_alvo_dia_filial_turno.csv` | **Base principal:** resto-ingesto, CMV e alvo no grão dia × filial × turno |
| `E3_cmv_linha.csv` | CMV por linha: desvio, razão de FC e perdas |
| `E3_cmv_dia_filial.csv` | Desvio de CMV por dia × filial |
| `E3_cmv_por_categoria.csv` | Desvio por categoria de insumo |
| `E3_cmv_por_insumo_abc.csv` | Curva ABC por insumo (desvio e consumo) |
| `E3_desperdicio_dia_filial_turno.csv` | Desperdício e resto-ingesto por pax |
| `E3_sobra_limpa_por_motivo.csv` | Ranking da sobra limpa por motivo |
| `E3_proteinas_perda.csv` | Perda das proteínas contra o limite |
| `E3_compras_atendimento.csv` | Atendimento e pendências de compras |

---

## 7. Como reproduzir

**No Google Colab**

1. Coloque os 5 CSVs em `dados_brutos/` (ou na pasta do Drive indicada em `DATA_RAW`).
2. Abra `notebooks/E3_sql.ipynb`.
3. Rode **Ambiente de execução → Reiniciar e executar tudo**.
4. O notebook gera o arquivo `.sql` e os CSVs na pasta de saída.

**Direto no DuckDB**, a partir da raiz do projeto:

```bash
mkdir -p dados_tratados
duckdb -c ".read sql/E3_consultas_prato_certo.sql"
```

O arquivo `.sql` é autossuficiente: carrega os CSVs, cria as visões, calcula o alvo e exporta os resultados.

---

## 8. Dados de entrada

| Arquivo | Linhas | Período | Conteúdo |
|---|---|---|---|
| `gastrocore_consumo_cmv.csv` | 20 | 01 a 04/03/2026 | CMV orçado e realizado, desvio, FC teórico e real, motivo do desvio |
| `gastrocore_desperdicio_rdc216.csv` | 30 | 01 a 04/03/2026 | Sobra limpa, resto-ingesto e pré-preparo, com pax, turno e temperatura |
| `gastrocore_filiais_pe.csv` | 5 | n/a | Cadastro de filiais |
| `gastrocore_processamento_proteinas.csv` | 18 | 02 a 14/11/2026 | Perda e fator de correção por proteína |
| `gastrocore_requisicoes_compras.csv` | 18 | 02 a 13/11/2026 | Compras, estoque e pendências |

---

## 9. Limitações e cuidados

Os resultados são **descritivos e preliminares**. O que condiciona a leitura:

- **Amostra pequena:** 4 dias e 16 linhas no grão do alvo. Todo resultado informa o *n*.
- **Dia da semana:** 7 das 16 linhas caem num domingo, então não há conclusão por dia da semana.
- **Fontes que não se ligam:** proteínas e compras usam outro código de unidade e outro mês.
- **CMV sem turno, pax e faturamento:** CMV por comensal e margem dependem de regra adicional.
- **Sem cardápio:** o erro de pax (previsto × real) não é calculável.
- **Sem nome da preparação** no desperdício: o ranking usa o motivo declarado.
- **Motivos de desvio** são autodeclarados pela operação, não auditados.
- **Sem dados de fornecedor:** não há análise de desempenho de fornecedor.
- **Padrão atípico:** FC real acima do teórico em 100% das linhas pode refletir fichas técnicas otimistas ou viés dos dados.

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
