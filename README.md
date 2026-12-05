# Prato Certo / GastroCore: Análise de CMV e Desperdício

Projeto Integrador APONTI (desafio de Análise de Dados do CESIC / GastroCore ERP).
Alimentação coletiva industrial, hospitalar e escolar.

> **Última atualização:** [preencher a data] | **Versão do README:** 1.0
> Os trechos marcados com **[a preencher]** dependem de entregas ainda não concluídas.

---

## 1. O que é este projeto

O GastroCore ERP registra compras, consumo e descarte de uma operação de alimentação coletiva, mas esses dados estão isolados. A diretoria sabe que o CMV (Custo de Mercadoria Vendida) estoura e que há desperdício além do aceitável, mas não sabe onde, por que nem com qual insumo.

**Pergunta principal:** onde nasce o desperdício? Quais padrões de consumo, cardápios e tipologias de cozinha mais geram distorção no CMV e descarte excessivo (sobra limpa vs. resto-ingesto)?

**Variável-alvo (`dia_nao_conforme`)**, no grão dia × filial × turno:

| Condição | Valor |
|---|---|
| Resto-ingesto > 35 g/pax **ou** desvio de CMV > 10% | 1 (não conforme) |
| Caso contrário | 0 |

**Metas do CESIC:** margem bruta operacional > 25%; resto-ingesto < 35 g por comensal; desvio de CMV ≤ 10% sobre o teto orçado.

> As análises medem **associação, não causa**.

---

## 2. Equipe

| Frente | Responsáveis |
|---|---|
| Modelo de negócio | Vivianne |
| Excel + SQL | Enderson e Patrícia |
| Python + EDA | Fernando e Yasmin |
| Perguntas + Power BI | Vivianne e Yasmin |

---

## 3. Entregas e status

| Entrega | Prazo | Produto | Peso | Status |
|---|---|---|---|---|
| E1 Negócio | 01/12 | Documento de compreensão (1 a 2 p.) | 10% | [a preencher] |
| E2 Excel | 02/12 | Planilha exploratória + aba "Problemas de qualidade" | 10% | Em andamento (CMV pronto) |
| E3 SQL | 04/12 | Consultas `.sql` comentadas + CSVs | 15% | Pronto (revisar e rodar no Colab) |
| E4 Python | 09/12 | Notebook, base analítica, base modelável, dicionário, README | 25% | [a preencher] |
| E5 EDA | 11/12 | Relatório de EDA com gráficos comentados | 20% | [a preencher] |
| E6 Power BI | 14/12 | Dashboard `.pbix`, medidas DAX e apresentação de 5 min | 20% | [a preencher] |

---

## 4. Estrutura de pastas

```
dados_brutos/        CSVs originais, nunca editados
sql/                 E3_consultas_prato_certo.sql
dados_tratados/      saídas do SQL e, na E4, base_analitica.csv e base_modelavel.csv
notebooks/           E3_sql.ipynb, EDA_CMV_P2.ipynb, E4_preparacao.ipynb, E5_eda.ipynb
dashboards/          E6_prato_certo.pbix
relatorios/          E1_compreensao_negocio.pdf, E2_exploracao.xlsx, relatório de EDA
README.md            este arquivo
```

**Convenção de nomes:** cada arquivo de entrega leva o código da entrega no início (por exemplo, `E3_consultas_prato_certo.sql`).

### Arquivos já produzidos

| Arquivo | O que é |
|---|---|
| `E3_consultas_prato_certo.sql` | Consultas da E3 (DuckDB), comentadas, na ordem do roteiro |
| `E3_sql.ipynb` | Notebook (Colab) que executa as consultas, gera o `.sql` e os CSVs |
| `E3_alvo_dia_filial_turno.csv` | **Base principal do alvo** (grão dia × filial × turno) |
| `E3_cmv_linha.csv` | CMV por linha: desvio, razão de FC e perdas |
| `E3_cmv_dia_filial.csv` | Desvio de CMV por dia × filial |
| `E3_cmv_por_categoria.csv` | Desvio por categoria de insumo |
| `E3_cmv_por_insumo_abc.csv` | Curva ABC por insumo (sobre o desvio e sobre o consumo) |
| `E3_desperdicio_dia_filial_turno.csv` | Desperdício e resto-ingesto por pax |
| `E3_sobra_limpa_por_motivo.csv` | Ranking da sobra limpa por motivo declarado |
| `E3_proteinas_perda.csv` | Perda das proteínas contra o limite |
| `E3_compras_atendimento.csv` | Atendimento e pendências de compras (em valor) |
| `E2_exploracao_P2_cmv.xlsx` | Parte de CMV da E2 (modelo para as demais fontes) |
| `EDA_CMV_P2.ipynb` | EDA exploratória do CMV e Quality Gate (10 regras) |

---

## 5. Dados de entrada

| Arquivo | Linhas | Período | Chave de unidade | Conteúdo |
|---|---|---|---|---|
| `gastrocore_consumo_cmv.csv` | 20 | 01 a 04/03/2026 | `id_filial` 1 a 4 | CMV orçado e realizado, desvio, FC teórico e real, motivo |
| `gastrocore_desperdicio_rdc216.csv` | 30 | 01 a 04/03/2026 | `id_filial` 1 a 4 | Sobra limpa, resto-ingesto, pré-preparo, pax, turno, temperatura |
| `gastrocore_filiais_pe.csv` | 5 | n/a | `id_filial` | Cadastro de filiais |
| `gastrocore_processamento_proteinas.csv` | 18 | 02 a 14/11/2026 | `unidade_codigo` | Perda e FC por proteína |
| `gastrocore_requisicoes_compras.csv` | 18 | 02 a 13/11/2026 | `unidade_codigo` | Compras, estoque e pendências |

**Dicionário de dados completo:** [a preencher na E4].

---

## 6. Como reproduzir a E3

1. Coloque os 5 CSVs em `dados_brutos/`.
2. Abra `notebooks/E3_sql.ipynb` no Google Colab.
3. Ajuste `DATA_RAW` (pasta dos CSVs) e `OUT` (pasta de saída) na célula de setup.
4. Use **Ambiente de execução > Reiniciar e executar tudo**.
5. O notebook gera o `.sql` e os CSVs na pasta `OUT`.

Para rodar apenas o `.sql`, a partir da raiz do projeto, com DuckDB:

```
duckdb -c ".read sql/E3_consultas_prato_certo.sql"
```

(a pasta `dados_tratados/` precisa existir antes).

---

## 7. Decisões de tratamento e premissas

| # | Decisão | Motivo |
|---|---|---|
| 1 | As junções usam sempre `id_filial` e data, nunca o nome | O CMV grafa "Cozinha Satelite" e o cadastro "Cozinha Satélite" |
| 2 | O desvio de CMV do dia × filial vale para todos os turnos do dia | O arquivo de CMV não tem turno |
| 3 | Dia × filial sem registro de CMV fica **nulo**, não zero | Ausência de registro não é ausência de desvio |
| 4 | O alvo segue a regra do roteiro (campo ausente conta como 0), com a coluna `alvo_completo` marcando os casos em que os dois componentes existem | Não esconder a incerteza |
| 5 | Resto-ingesto em g/pax é calculado só a partir das linhas de resto-ingesto | O arquivo grava 0,0 nas linhas de sobra limpa como valor ausente |
| 6 | O desperdício em R$ está subestimado | O custo do resto-ingesto vem zerado no arquivo |
| 7 | Tolerância de R$ 0,01 nas conferências aritméticas | Arredondamento (em % a diferença máxima é 0,005) |
| 8 | A Curva ABC usa classes A até 80%, B até 95% e C acima; o insumo que cruza o limite entra na classe | Convenção documentada |
| 9 | A tipologia usa o `tipo_operacao` do cadastro | O cadastro não traz industrial, hospitalar e escolar |
| 10 | Dados sintéticos, se houver, são rotulados e nunca misturados aos achados reais | Integridade |
| 11 | A base modelável (E4) **não** contém resto-ingesto, desvio de CMV nem custo do desperdício | Evitar vazamento do alvo |
| 12 | RDC 216 é só referência; as fórmulas de sobra limpa e resto-ingesto vêm da literatura de nutrição | A RDC não traz essas fórmulas. **[citar a fonte]** |

Novas decisões entram nesta tabela no mesmo dia em que forem tomadas.

---

## 8. Resultados preliminares (CMV, 4 dias)

| Indicador | Valor |
|---|---|
| CMV orçado / realizado | R$ 102.025,50 / R$ 109.563,35 |
| Desvio de CMV | R$ 7.537,85 (7,4% do orçado) |
| Linhas com desvio acima de 10% | 7 de 20 |
| Origem do desvio | Todo explicado pelo fator de correção (FC real acima do teórico em 20 de 20 linhas) |
| Concentração | 3 linhas (alcatra e acém no Recife, acém em Suape) = 51,2% do desvio |
| Categoria | Proteína bovina = 64,6% do desvio |
| Filiais | Recife concentra o dinheiro (62,9%); Suape é a pior em percentual (8,3%) |
| Alvo | 16 linhas dia × filial × turno, 6 não conformes, 10 com os dois componentes |

> Resultados descritivos e preliminares. Devem ser relidos com a amostra completa.

---

## 9. Limitações conhecidas

- **Amostra pequena:** 4 dias, 20 linhas de CMV e 16 linhas no grão do alvo. Todo resultado deve informar o n.
- **Dia da semana:** 7 das 16 linhas do alvo caem num domingo; a análise por dia da semana não permite conclusão.
- **Sem chave comum:** proteínas e compras usam outro código de unidade e outro período; não se ligam ao CMV e ao desperdício.
- **Sem turno, pax e faturamento no CMV:** não é possível calcular CMV por pax nem margem sem uma regra adicional.
- **Sem cardápio:** o erro de pax (previsto × real) não é calculável.
- **Sem nome da preparação** no desperdício: o ranking usa o motivo declarado (texto livre).
- **Motivos de desvio** são declarados pela operação e não auditados.
- **Sem dados de fornecedor:** nenhuma análise de desempenho de fornecedor é possível.
- **Padrão atípico:** FC real acima do teórico em 100% das linhas; pode refletir fichas técnicas otimistas ou viés nos dados.

---

## 10. Próximos passos

- [ ] Rodar o notebook da E3 no Colab e revisar os comentários do `.sql`
- [ ] Concluir a E2 para as demais fontes (desperdício, filiais, proteínas, compras)
- [ ] E4: base analítica, base modelável, dicionário de dados
- [ ] E5: relatório de EDA com as hipóteses avaliadas
- [ ] E6: dashboard com filtros por filial e período, medidas DAX documentadas
- [ ] Definir com o professor: regra de margem bruta e uso do erro de pax
- [ ] Citar a fonte das fórmulas de sobra limpa e resto-ingesto

---

## 11. Histórico de atualizações

| Data | Alteração |
|---|---|
| [preencher] | Versão 1.0: estrutura, entregas, decisões da E3 e limitações |
