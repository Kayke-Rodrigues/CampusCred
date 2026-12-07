# CampusCred — Dicionário de Dados Completo

Referência detalhada das **10 tabelas**, **3 views** e **12 índices** implementados no esquema `CAMPUSCRED` ([01_ddl_drop_create.sql](../sql/01_ddl_drop_create.sql) e [03_views_consultas.sql](../sql/03_views_consultas.sql)).

---

## 1. Tabelas (10)

### 1.1 `EVENTO`
Eventos acadêmicos institucionais do campus.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_evento` | `NUMBER` | Não | `IDENTITY` | `PK_EVENTO` | Identificador único do evento |
| `nome` | `VARCHAR2(150)` | Não | — | `UQ_EVENTO_NOME_INICIO` | Nome oficial do evento |
| `descricao` | `VARCHAR2(500)` | Sim | — | — | Descrição resumida da edição |
| `data_inicio` | `DATE` | Não | — | `UQ_EVENTO_NOME_INICIO` | Data de início do evento |
| `data_fim` | `DATE` | Não | — | `CHK_EVENTO_DATAS (>= data_inicio)` | Data de encerramento |
| `local_campus` | `VARCHAR2(120)` | Não | — | — | Campus ou bloco principal |
| `status` | `VARCHAR2(20)` | Não | `'PLANEJADO'` | `CHK_EVENTO_STATUS` | `PLANEJADO`, `INSCRICOES_ABERTAS`, `EM_ANDAMENTO`, `ENCERRADO`, `CANCELADO` |
| `criado_em` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Data/hora de cadastro |

### 1.2 `PALESTRANTE`
Docentes e convidados ministrantes.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_palestrante` | `NUMBER` | Não | `IDENTITY` | `PK_PALESTRANTE` | Identificador único |
| `nome` | `VARCHAR2(120)` | Não | — | — | Nome completo |
| `email` | `VARCHAR2(150)` | Não | — | `UQ_PALESTRANTE_EMAIL`, `CHK_PALESTRANTE_EMAIL` | E-mail de contato contendo `@` |
| `instituicao` | `VARCHAR2(120)` | Não | — | — | Empresa ou instituição de origem |
| `minibio` | `VARCHAR2(500)` | Sim | — | — | Mini biografia profissional |
| `criado_em` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Data/hora de cadastro |

### 1.3 `ATIVIDADE`
Palestras, minicursos, workshops e mesas-redondas vinculadas a um evento.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_atividade` | `NUMBER` | Não | `IDENTITY` | `PK_ATIVIDADE` | Identificador único |
| `id_evento` | `NUMBER` | Não | — | `FK_ATIVIDADE_EVENTO` | Referência para `EVENTO.id_evento` |
| `id_palestrante` | `NUMBER` | Não | — | `FK_ATIVIDADE_PALESTRANTE` | Referência para `PALESTRANTE.id_palestrante` |
| `titulo` | `VARCHAR2(150)` | Não | — | — | Título da atividade |
| `tipo` | `VARCHAR2(20)` | Não | — | `CHK_ATIVIDADE_TIPO` | `PALESTRA`, `MINICURSO`, `WORKSHOP`, `MESA_REDONDA` |
| `local_sala` | `VARCHAR2(100)` | Não | — | — | Auditório ou laboratório |
| `data_hora_inicio` | `TIMESTAMP` | Não | — | — | Início da janela de horário |
| `data_hora_fim` | `TIMESTAMP` | Não | — | `CHK_ATIVIDADE_HORARIO (> inicio)` | Término da janela de horário |
| `vagas_totais` | `NUMBER(5)` | Não | — | `CHK_ATIVIDADE_VAGAS (> 0)` | Capacidade máxima de confirmados |
| `carga_horaria` | `NUMBER(4,1)` | Não | — | `CHK_ATIVIDADE_CARGA (> 0)` | Carga horária certificável (h) |
| `percentual_min_cert` | `NUMBER(5,2)` | Não | `75.00` | `CHK_ATIVIDADE_PERC_MIN (0..100)` | Frequência mínima para certificado (%) |
| `status` | `VARCHAR2(20)` | Não | `'ABERTA'` | `CHK_ATIVIDADE_STATUS` | `ABERTA`, `ENCERRADA`, `CANCELADA` |

### 1.4 `PARTICIPANTE`
Discentes, docentes, técnicos e público externo.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_participante` | `NUMBER` | Não | `IDENTITY` | `PK_PARTICIPANTE` | Identificador único |
| `nome` | `VARCHAR2(120)` | Não | — | — | Nome completo |
| `email` | `VARCHAR2(150)` | Não | — | `UQ_PARTICIPANTE_EMAIL`, `CHK_PARTICIPANTE_EMAIL` | E-mail único válido |
| `prontuario_cpf` | `VARCHAR2(20)` | Não | — | `UQ_PARTICIPANTE_DOC` | Prontuário IFSP ou CPF |
| `tipo_vinculo` | `VARCHAR2(20)` | Não | — | `CHK_PARTICIPANTE_VINC` | `DISCENTE`, `DOCENTE`, `TECNICO`, `EXTERNO` |
| `curso_ou_origem` | `VARCHAR2(100)` | Sim | — | — | Curso/turma ou comunidade externa |
| `ativo` | `CHAR(1)` | Não | `'S'` | `CHK_PARTICIPANTE_ATIVO ('S','N')` | Flag de cadastro ativo |
| `criado_em` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Data/hora de cadastro |

### 1.5 `INSCRICAO`
Associação entre participante e atividade com status e posição na fila.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_inscricao` | `NUMBER` | Não | `IDENTITY` | `PK_INSCRICAO` | Identificador único |
| `id_atividade` | `NUMBER` | Não | — | `FK_INSCRICAO_ATIVIDADE`, `UQ_INSCRICAO_ATIV_PART` | Atividade inscrita |
| `id_participante` | `NUMBER` | Não | — | `FK_INSCRICAO_PARTICIPANTE`, `UQ_INSCRICAO_ATIV_PART` | Participante inscrito |
| `status` | `VARCHAR2(20)` | Não | — | `CHK_INSCRICAO_STATUS`, `CHK_INSCRICAO_FILA_COER` | `CONFIRMADA`, `LISTA_ESPERA`, `CANCELADA` |
| `posicao_fila` | `NUMBER(5)` | Sim | — | `CHK_INSCRICAO_POS_FILA (> 0)`, `CHK_INSCRICAO_FILA_COER` | Posição FIFO quando `LISTA_ESPERA`; `NULL` nos demais casos |
| `data_inscricao` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Momento da inscrição inicial |
| `data_atualizacao` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Última atualização de status |

### 1.6 `SESSAO_CHAMADA`
Blocos/momentos de conferência de presença dentro de uma atividade.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_sessao` | `NUMBER` | Não | `IDENTITY` | `PK_SESSAO_CHAMADA` | Identificador único |
| `id_atividade` | `NUMBER` | Não | — | `FK_SESSAO_ATIVIDADE`, `UQ_SESSAO_ATIV_NUM` | Atividade relacionada |
| `numero_sessao` | `NUMBER(3)` | Não | — | `CHK_SESSAO_NUMERO (> 0)`, `UQ_SESSAO_ATIV_NUM` | Número sequencial da chamada na atividade |
| `titulo_sessao` | `VARCHAR2(120)` | Não | — | — | Descrição do bloco da chamada |
| `data_hora_sessao` | `TIMESTAMP` | Não | — | — | Horário da realização da chamada |

### 1.7 `PRESENCA`
Registro de presença individual por sessão e inscrição.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_presenca` | `NUMBER` | Não | `IDENTITY` | `PK_PRESENCA` | Identificador único |
| `id_sessao` | `NUMBER` | Não | — | `FK_PRESENCA_SESSAO`, `UQ_PRESENCA_SESS_INSC` | Sessão de chamada |
| `id_inscricao` | `NUMBER` | Não | — | `FK_PRESENCA_INSCRICAO`, `UQ_PRESENCA_SESS_INSC` | Inscrição avaliada |
| `presente` | `CHAR(1)` | Não | — | `CHK_PRESENCA_FLAG ('S','N')` | `'S'` para presente, `'N'` para ausente |
| `registrado_em` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Data/hora do lançamento |

### 1.8 `CERTIFICADO`
Certificados homologados para inscrições que atingiram a frequência mínima.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_certificado` | `NUMBER` | Não | `IDENTITY` | `PK_CERTIFICADO` | Identificador único |
| `id_inscricao` | `NUMBER` | Não | — | `FK_CERTIFICADO_INSCRICAO`, `UQ_CERTIFICADO_INSCRICAO` | Inscrição certificada (1:1) |
| `codigo_validacao` | `VARCHAR2(40)` | Não | — | `UQ_CERTIFICADO_CODIGO` | Código público único (`CCR-AAAA-ATIV-INSC-HASH`) |
| `percentual_presenca` | `NUMBER(5,2)` | Não | — | `CHK_CERTIFICADO_PERC (0..100)` | Snapshot da frequência apurada na emissão |
| `carga_horaria` | `NUMBER(4,1)` | Não | — | `CHK_CERTIFICADO_CARGA (> 0)` | Snapshot da carga horária homologada |
| `emitido_em` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Timestamp da emissão |

### 1.9 `AUDITORIA_INSCRICAO`
Trilha automática populada pela trigger `TRG_INSCRICAO_AUDITORIA`.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_auditoria` | `NUMBER` | Não | `IDENTITY` | `PK_AUDITORIA_INSCRICAO` | Identificador único |
| `id_inscricao` | `NUMBER` | Não | — | `FK_AUDITORIA_INSCRICAO` | Inscrição auditada |
| `operacao` | `VARCHAR2(10)` | Não | — | `CHK_AUDITORIA_OPERACAO ('INSERT','UPDATE')` | Tipo do evento DML |
| `status_anterior` | `VARCHAR2(20)` | Sim | — | — | Status anterior (`NULL` em `INSERT`) |
| `status_novo` | `VARCHAR2(20)` | Não | — | — | Status resultante |
| `usuario_bd` | `VARCHAR2(60)` | Não | `USER` | — | Usuário Oracle que executou a operação |
| `registrado_em` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Momento do disparo da trigger |
| `observacao` | `VARCHAR2(250)` | Sim | — | — | Contexto legível (ex.: promoção automática) |

### 1.10 `LOG_ERRO`
Registro persistente de exceções via `PRAGMA AUTONOMOUS_TRANSACTION`.

| Coluna | Tipo Oracle | Nulo | Default | Restrições | Descrição |
|---|---|---|---|---|---|
| `id_log` | `NUMBER` | Não | `IDENTITY` | `PK_LOG_ERRO` | Identificador único |
| `origem` | `VARCHAR2(100)` | Não | — | — | Nome da procedure/package/trigger de origem |
| `codigo_erro` | `NUMBER(10)` | Não | — | — | Código `SQLCODE` ou `-20001..-20007` |
| `mensagem_erro` | `VARCHAR2(4000)` | Não | — | — | Descrição do erro (`SQLERRM` ou negócio) |
| `contexto` | `VARCHAR2(1000)` | Sim | — | — | Parâmetros recebidos na chamada |
| `usuario_bd` | `VARCHAR2(60)` | Não | `USER` | — | Usuário Oracle da sessão |
| `ocorrido_em` | `TIMESTAMP` | Não | `SYSTIMESTAMP` | — | Data/hora exata da ocorrência |

---

## 2. Views Analíticas (3)

| View | Objetivo | Tabelas Envolvidas |
|---|---|---|
| `VW_ATIVIDADES_LOTACAO` | Consolida vagas totais, confirmados, lista de espera, vagas livres e taxa de ocupação (%) de cada atividade. | `ATIVIDADE`, `EVENTO`, `PALESTRANTE`, `INSCRICAO` |
| `VW_FREQUENCIA_PARTICIPANTES` | Apura total de sessões, presenças, percentual de frequência e flag `elegivel_certificado` (`S`/`N`). | `INSCRICAO`, `ATIVIDADE`, `PARTICIPANTE`, `SESSAO_CHAMADA`, `PRESENCA` |
| `VW_CERTIFICADOS_EMITIDOS` | Alimenta listagem e validação pública por `codigo_validacao`. | `CERTIFICADO`, `INSCRICAO`, `PARTICIPANTE`, `ATIVIDADE`, `EVENTO`, `PALESTRANTE` |

---

## 3. Índices Justificados (12)

*(Além dos índices únicos criados automaticamente pelo Oracle para todas as PKs e constraints `UNIQUE`.)*

| Índice | Tabela (Colunas) | Justificativa Técnica |
|---|---|---|
| `IDX_ATIVIDADE_EVENTO` | `ATIVIDADE (id_evento)` | Indexa FK para evitar *table lock* em alterações na tabela pai e acelerar listagens por evento. |
| `IDX_ATIVIDADE_PALESTRANTE` | `ATIVIDADE (id_palestrante)` | Acelera `JOIN`s em `VW_ATIVIDADES_LOTACAO` e consulta `LEFT OUTER JOIN` por palestrante. |
| `IDX_ATIVIDADE_HORARIO` | `ATIVIDADE (data_hora_inicio, data_hora_fim)` | Otimiza a checagem de sobreposição de janelas de horário em `fnc_verificar_conflito_horario`. |
| `IDX_INSCRICAO_ATIV_STATUS` | `INSCRICAO (id_atividade, status, posicao_fila)` | Índice composto que atende simultaneamente contagem de confirmados e leitura FIFO da fila em `prc_inscrever_participante` e `prc_cancelar_inscricao`. |
| `IDX_INSCRICAO_PARTICIP` | `INSCRICAO (id_participante, status)` | Acelera busca das atividades confirmadas de um participante em `fnc_verificar_conflito_horario`. |
| `IDX_SESSAO_ATIVIDADE` | `SESSAO_CHAMADA (id_atividade)` | Acelera `COUNT(*)` de sessões da atividade em `fnc_calcular_percentual_presenca` e `VW_FREQUENCIA_PARTICIPANTES`. |
| `IDX_PRESENCA_SESSAO` | `PRESENCA (id_sessao)` | Indexa FK e acelera montagem da matriz de chamada por atividade. |
| `IDX_PRESENCA_INSCRICAO` | `PRESENCA (id_inscricao, presente)` | Permite *index-only scan* para contagem de presenças (`presente = 'S'`) por inscrição. |
| `IDX_AUDITORIA_INSCRICAO` | `AUDITORIA_INSCRICAO (id_inscricao)` | Indexa FK e acelera rastreamento histórico de uma inscrição específica. |
| `IDX_AUDITORIA_DATA` | `AUDITORIA_INSCRICAO (registrado_em DESC)` | Otimiza o painel ao vivo de auditoria ordenado pelos eventos mais recentes. |
| `IDX_LOG_ERRO_DATA` | `LOG_ERRO (ocorrido_em DESC)` | Otimiza o painel ao vivo de erros ordenado pelos incidentes mais recentes. |
| `IDX_LOG_ERRO_ORIGEM` | `LOG_ERRO (origem)` | Facilita filtragem diagnóstica por procedure/rotina específica. |
