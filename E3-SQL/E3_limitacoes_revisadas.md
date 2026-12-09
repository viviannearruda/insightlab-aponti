# E3: limitações e tratamento

## Tratadas
- **Alvo incompleto.** Só 10 das 16 linhas têm os dois componentes. A coluna `dia_nao_conforme` segue a regra do roteiro; a nova `dia_nao_conforme_estrito` separa 6 não conformes, 6 conformes e 4 indeterminados. Mesmo no cenário mais desfavorável às demais, Suape (66,7% a 100%) não é ultrapassada; Caruaru pode, no máximo, empatar.
- **CMV sem turno.** A única combinação dia × filial com desvio acima de 10% (Caruaru, 04/03) tem um só turno. Portanto, repetir o CMV por turno não inflou o alvo nesta amostra. Foi incluída também uma visão por dia × filial.

## Tratadas em parte
- **Custo zero do resto-ingesto.** Estimativa para os 517,9 kg: de R$ 2.848 (R$ 5,50/kg) a R$ 7.251 (R$ 14,00/kg). O desperdício registrado nos demais tipos soma R$ 4.005. É cenário, não medição.
- **Sem nome de preparação.** O prato e a causa foram lidos manualmente de `motivo_declarado`, quando citados. Em 9 dos 15 registros de sobra limpa (R$ 1.801,80 de R$ 3.598,60) a causa não é informada.
- **Sem tipologia.** Proteínas e compras receberam industrial/hospitalar/escolar pelo código da unidade (`schema.sql`). As filiais de CMV e desperdício continuam sem essa classificação.

## Permanecem
- Amostra de 4 dias (7 das 16 linhas num domingo): não há conclusão por dia da semana.
- Proteínas e compras fora do alvo: unidades diferentes e períodos sem sobreposição (novembro × março).
- O pax disponível é o de refeições **produzidas**; o indicador da CESIC usa refeições **servidas**.
- A meta de CMV % por filial (`meta_cmv_percentual`) não pode ser calculada sem faturamento.
- A visão diária pode esconder um turno ruim (Recife, 01/03: jantar com 41,9 g, média do dia 32,8 g).

## O que pedir para as próximas coletas
1. Turno no consumo de CMV.
2. Resto-ingesto e CMV em todos os dias, filiais e turnos, por várias semanas.
3. Nome da preparação, causa em lista fechada e custo por kg no resto-ingesto.
4. Refeições servidas e faturamento.
5. Tabela de correspondência entre `unidade_codigo` e `id_filial`, se existir.
