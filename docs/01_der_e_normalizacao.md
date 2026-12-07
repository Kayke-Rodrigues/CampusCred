# CampusCred — Modelagem de Dados (DER Conceitual, Lógico e 3FN)

Este documento apresenta os diagramas **DER Conceitual** e **DER Lógico** do **CampusCred** (esquema Oracle `CAMPUSCRED`) e a justificativa de normalização até a **Terceira Forma Normal (3FN)**, em total correspondência com [01_ddl_drop_create.sql](../sql/01_ddl_drop_create.sql).

### Modelo Conceitual (Entidades, Relacionamentos e Cardinalidades)
![DER Conceitual CampusCred](der_conceitual_campuscred.png)

### Modelo Lógico (10 Tabelas 3FN, Chaves PK/FK/UK e Tipos Oracle)
![DER Lógico CampusCred](der_campuscred.png)

---

## 1. Modelo Conceitual e Cardinalidades

O domínio modela o ciclo completo de eventos acadêmicos no campus (ex.: **XV Semana de TSI — IFSP Araraquara**): cadastro de eventos, atividades ministradas por palestrantes, inscrições de participantes com controle de vagas e lista de espera, apuração de presença por sessões de chamada, emissão de certificados (`>= 75%`), trilha de auditoria e log autônomo de erros.

```mermaid
erDiagram
    EVENTO ||--o{ ATIVIDADE : "possui (1:N)"
    PALESTRANTE ||--o{ ATIVIDADE : "ministra (1:N)"
    ATIVIDADE ||--o{ INSCRICAO : "recebe (1:N)"
    PARTICIPANTE ||--o{ INSCRICAO : "realiza (1:N)"
    ATIVIDADE ||--o{ SESSAO_CHAMADA : "divide-se em (1:N)"
    SESSAO_CHAMADA ||--o{ PRESENCA : "registra (1:N)"
    INSCRICAO ||--o{ PRESENCA : "possui (1:N)"
    INSCRICAO ||--o| CERTIFICADO : "gera (1:0..1)"
    INSCRICAO ||--o{ AUDITORIA_INSCRICAO : "audita (1:N)"

    EVENTO {
        NUMBER id_evento PK
        VARCHAR2 nome UK
        DATE data_inicio UK
        DATE data_fim
        VARCHAR2 local_campus
        VARCHAR2 status
    }

    PALESTRANTE {
        NUMBER id_palestrante PK
        VARCHAR2 nome
        VARCHAR2 email UK
        VARCHAR2 instituicao
        VARCHAR2 minibio
    }

    ATIVIDADE {
        NUMBER id_atividade PK
        NUMBER id_evento FK
        NUMBER id_palestrante FK
        VARCHAR2 titulo
        VARCHAR2 tipo
        VARCHAR2 local_sala
        TIMESTAMP data_hora_inicio
        TIMESTAMP data_hora_fim
        NUMBER vagas_totais
        NUMBER carga_horaria
        NUMBER percentual_min_cert
        VARCHAR2 status
    }

    PARTICIPANTE {
        NUMBER id_participante PK
        VARCHAR2 nome
        VARCHAR2 email UK
        VARCHAR2 prontuario_cpf UK
        VARCHAR2 tipo_vinculo
        VARCHAR2 curso_ou_origem
        CHAR ativo
    }

    INSCRICAO {
        NUMBER id_inscricao PK
        NUMBER id_atividade FK
        NUMBER id_participante FK
        VARCHAR2 status
        NUMBER posicao_fila
        TIMESTAMP data_inscricao
        TIMESTAMP data_atualizacao
    }

    SESSAO_CHAMADA {
        NUMBER id_sessao PK
        NUMBER id_atividade FK
        NUMBER numero_sessao
        VARCHAR2 titulo_sessao
        TIMESTAMP data_hora_sessao
    }

    PRESENCA {
        NUMBER id_presenca PK
        NUMBER id_sessao FK
        NUMBER id_inscricao FK
        CHAR presente
        TIMESTAMP registrado_em
    }

    CERTIFICADO {
        NUMBER id_certificado PK
        NUMBER id_inscricao FK
        VARCHAR2 codigo_validacao UK
        NUMBER percentual_presenca
        NUMBER carga_horaria
        TIMESTAMP emitido_em
    }

    AUDITORIA_INSCRICAO {
        NUMBER id_auditoria PK
        NUMBER id_inscricao FK
        VARCHAR2 operacao
        VARCHAR2 status_anterior
        VARCHAR2 status_novo
        VARCHAR2 usuario_bd
        TIMESTAMP registrado_em
        VARCHAR2 observacao
    }

    LOG_ERRO {
        NUMBER id_log PK
        VARCHAR2 origem
        NUMBER codigo_erro
        VARCHAR2 mensagem_erro
        VARCHAR2 contexto
        VARCHAR2 usuario_bd
        TIMESTAMP ocorrido_em
    }
```

### Resumo das Cardinalidades
| Relacionamento | Cardinalidade | Regra de Negócio |
|---|---|---|
| `EVENTO` → `ATIVIDADE` | `1 : N` | Um evento possui diversas atividades; toda atividade pertence a exatamente um evento. |
| `PALESTRANTE` → `ATIVIDADE` | `1 : N` | Um palestrante pode ministrar zero ou várias atividades; cada atividade possui um palestrante titular. |
| `PARTICIPANTE` ↔ `ATIVIDADE` (via `INSCRICAO`) | `N : M` resolvido por associativa `INSCRICAO` | Um participante se inscreve em várias atividades (sem choque de horário) e cada atividade recebe vários participantes, com unicidade `(id_atividade, id_participante)`. |
| `ATIVIDADE` → `SESSAO_CHAMADA` | `1 : N` | Uma atividade é dividida em 1 ou mais blocos/sessões de chamada (`UQ (id_atividade, numero_sessao)`). |
| `SESSAO_CHAMADA` × `INSCRICAO` → `PRESENCA` | `1 : N` / `1 : N` | Cada inscrição tem no máximo um registro de presença (`S`/`N`) por sessão (`UQ (id_sessao, id_inscricao)`). |
| `INSCRICAO` → `CERTIFICADO` | `1 : 0..1` | Uma inscrição confirmada com frequência `>= percentual_min_cert` gera no máximo 1 certificado (`UQ (id_inscricao)`). |
| `INSCRICAO` → `AUDITORIA_INSCRICAO` | `1 : N` | Toda criação ou mudança de status de uma inscrição gera histórico automático via trigger. |
| `LOG_ERRO` | Tabela operacional independente | Registra exceções de qualquer rotina PL/SQL em transação autônoma (sem FK para que falhas com IDs inexistentes, como `ORA-20001`, também sejam gravadas). |

---

## 2. Modelo Lógico e Integridade Referencial

- **Chaves Primárias:** Todas as 10 tabelas utilizam chaves artificiais `NUMBER GENERATED BY DEFAULT ON NULL AS IDENTITY` (recurso nativo moderno do Oracle 12c+/21c/23ai), garantindo simplicidade nos `JOIN`s e imutabilidade das chaves.
- **Chaves Naturais protegidas por `UNIQUE`:**
  - `EVENTO(nome, data_inicio)`
  - `PALESTRANTE(email)`
  - `PARTICIPANTE(email)` e `PARTICIPANTE(prontuario_cpf)`
  - `INSCRICAO(id_atividade, id_participante)`
  - `SESSAO_CHAMADA(id_atividade, numero_sessao)`
  - `PRESENCA(id_sessao, id_inscricao)`
  - `CERTIFICADO(id_inscricao)` e `CERTIFICADO(codigo_validacao)`
- **Integridade de Domínio (`CHECK`):**
  - Datas e horários coerentes (`data_fim >= data_inicio`, `data_hora_fim > data_hora_inicio`).
  - Coerência condicional da lista de espera em `INSCRICAO`:
    ```sql
    (status = 'LISTA_ESPERA' AND posicao_fila IS NOT NULL)
    OR (status <> 'LISTA_ESPERA' AND posicao_fila IS NULL)
    ```
  - Valores enumerados de status, tipo de atividade, vínculo e flags (`S`/`N`).

---

## 3. Justificativa de Normalização (1FN → 2FN → 3FN)

### Primeira Forma Normal (1FN)
- Todos os atributos são **atômicos** e monovalorados.
- Não existem grupos repetitivos (por exemplo, sessões de chamada e presenças não foram embutidas em colunas `presenca_1, presenca_2...` ou listas separadas por vírgula; foram separadas nas tabelas `SESSAO_CHAMADA` e `PRESENCA`).
- Toda tabela possui chave primária definida.

### Segunda Forma Normal (2FN)
- Todas as tabelas estão em 1FN e não possuem **dependências parciais**.
- Como todas as chaves primárias são simples (`IDENTITY`), e mesmo considerando as chaves candidatas compostas (`(id_atividade, id_participante)` em `INSCRICAO` e `(id_sessao, id_inscricao)` em `PRESENCA`), todos os atributos não-chave dependem integralmente da combinação completa:
  - Em `INSCRICAO`, `status`, `posicao_fila` e `data_inscricao` dependem da inscrição específica daquele participante naquela atividade — dados do participante ficam em `PARTICIPANTE` e dados da atividade em `ATIVIDADE`.
  - Em `PRESENCA`, `presente` e `registrado_em` dependem do par `(id_sessao, id_inscricao)`.

### Terceira Forma Normal (3FN)
- Não existem **dependências transitivas** entre atributos não-chave:
  - Dados do palestrante (`nome`, `email`, `instituicao`, `minibio`) foram isolados em `PALESTRANTE` em vez de repetidos em `ATIVIDADE`.
  - Dados do evento (`nome`, `local_campus`, datas) foram isolados em `EVENTO` em vez de repetidos em `ATIVIDADE`.
  - Total de vagas ocupadas, vagas disponíveis e percentual de frequência **não são armazenados como colunas redundantes** em `ATIVIDADE` ou `INSCRICAO` — são calculados dinamicamente por views (`VW_ATIVIDADES_LOTACAO`, `VW_FREQUENCIA_PARTICIPANTES`) e pela function `fnc_calcular_percentual_presenca`.

### Decisão Arquitetural sobre `CERTIFICADO` (Snapshot Histórico)
As colunas `CERTIFICADO.carga_horaria` e `CERTIFICADO.percentual_presenca` representam um **snapshot imutável no instante da emissão** (análogo ao `preco_unitario` em um item de nota fiscal). Se a coordenação corrigir posteriormente a carga horária planejada de uma atividade ou reabrir uma sessão, certificados já emitidos preservam fielmente o valor homologado no momento da emissão, sem violar a 3FN do ponto de vista semântico (ambos os valores dependem funcionalmente do evento de emissão `id_certificado`, e não do valor mutável atual de `ATIVIDADE`).
