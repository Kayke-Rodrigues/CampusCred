# CampusCred — Relatório Técnico

**Disciplina:** Banco de Dados 2 (`ARQDBA2`) — Tecnologia em Sistemas para Internet (TSI)  
**Docente:** Profª Renata Maria Porto Vanni  
**Equipe:** Kayke Rodrigues (`AQ3036804`) e Eduardo Silva (`AQ3036995`)  
**Instituição:** IFSP Campus Araraquara  
**Data de entrega:** 07/12/2026

---

## 1. Problema, Usuários e Escopo

### 1.1 Problema Real
Na organização de eventos acadêmicos do campus — como a **Semana de TSI** —, inscrições, listas de espera, controle de presença e emissão de certificados costumam depender de formulários genéricos e planilhas manuais. Isso provoca quatro dores recorrentes:
1. **Superlotação de laboratórios** (*overbooking*) quando vários alunos se inscrevem simultaneamente nas últimas vagas;
2. **Choque de horários** quando um participante ocupa vaga em duas atividades simultâneas, desperdiçando assento em uma delas;
3. **Vagas ociosas após desistências**, pela dificuldade operacional de acionar manualmente a fila de espera em ordem de chegada;
4. **Inconsistência e atraso em certificados**, devido à apuração manual de frequência mínima (`>= 75%`) e ausência de validação pública por código.

### 1.2 Perfis de Usuários
- **Participantes** (discentes, docentes, técnicos e público externo): consultam catálogo, realizam/cancelam inscrições e validam certificados.
- **Organizadores / Monitores de Sala:** lançam presenças por sessão de chamada e disparam a emissão em lote de certificados.
- **Coordenação / Auditoria:** monitora lotação, frequência, trilha de auditoria (`AUDITORIA_INSCRICAO`) e incidentes (`LOG_ERRO`) com perfil somente leitura.

---

## 2. Arquitetura da Solução

```mermaid
flowchart LR
    UI["Frontend Web SPA<br/>HTML5 / CSS3 / JS"] -->|REST JSON| API["Backend Python<br/>FastAPI + Pydantic"]
    API -->|python-oracledb Thin Mode| DB[("Oracle Database<br/>21c XE / 23ai Free<br/>Esquema CAMPUSCRED")]
    DB --> PKG["PKG_CAMPUSCRED<br/>2 Functions + 3 Procedures"]
    DB --> TRG["TRG_INSCRICAO_AUDITORIA<br/>Trigger DML AFTER"]
    DB --> LOG["prc_registrar_log_erro<br/>PRAGMA AUTONOMOUS_TRANSACTION"]
    DB --> VWS["3 Views Analíticas +<br/>10 Tabelas 3FN + Roles RBAC"]
```

- **Camada de Dados (Oracle Database):** Concentra a integridade referencial, regras de negócio críticas (`PKG_CAMPUSCRED`), controle de concorrência (`SELECT ... FOR UPDATE`), auditoria automática (`TRG_INSCRICAO_AUDITORIA`), log persistente de falhas (`prc_registrar_log_erro`) e segurança por roles (`RL_CAMPUSCRED_LEITURA` e `RL_CAMPUSCRED_APP`).
- **Camada de Aplicação (`app/`):** API REST em **Python 3.12 + FastAPI** conectada via **`python-oracledb` em modo thin** (sem necessidade de Oracle Instant Client). O backend não duplica regras de negócio críticas: invoca diretamente `PKG_CAMPUSCRED` via `cursor.callproc` e traduz códigos reais `ORA-200xx` em respostas HTTP claras para a interface web.
- **Portabilidade e Deploy em Nuvem:** Testado nativamente em **Oracle 21c XE (`XEPDB1`)**, acompanhado de [docker-compose.yml](../docker-compose.yml) com **Oracle 23ai Free** e publicado online com HTTPS em **https://104-131-179-190.sslip.io** (VPS Linux rodando containers isolados de Oracle 23ai Free em rede privada sem porta 1521 exposta, FastAPI não-root e Caddy HTTPS).

---

## 3. Principais Decisões Técnicas

1. **Regras críticas no banco (PL/SQL Package) em vez de apenas na API:** Garante que qualquer cliente (web, SQL Developer, scripts administrativos) obedeça exatamente às mesmas invariantes de lotação, conflito de horário, fila de espera e certificação.
2. **Controle de concorrência sem deadlock (`SELECT ... FOR UPDATE`):**
   - `prc_inscrever_participante` adquire bloqueio exclusivo na linha de `ATIVIDADE` e, em seguida, na linha de `PARTICIPANTE` (ordem hierárquica fixa `ATIVIDADE → PARTICIPANTE → INSCRICAO`), serializando tanto a disputa pelas últimas vagas quanto tentativas simultâneas do mesmo participante em atividades conflitantes.
   - `prc_cancelar_inscricao` adquire locks na mesma ordem hierárquica (`ATIVIDADE → INSCRICAO`), prevenindo deadlocks quando cancelamentos e novas inscrições ocorrem simultaneamente na mesma atividade.
   - `prc_emitir_certificados_atividade` também aplica `FOR UPDATE` em `ATIVIDADE` (serializando emissões concorrentes sem colisão `ORA-00001`) e rejeita atividades `CANCELADA` (`ORA-20005`).
3. **Transação Autônoma para `LOG_ERRO`:** Como toda falha de negócio executa `ROLLBACK` antes de propagar `RAISE_APPLICATION_ERROR`, um `INSERT` comum em `LOG_ERRO` seria desfeito. Com `PRAGMA AUTONOMOUS_TRANSACTION` em `prc_registrar_log_erro`, o registro do erro recebe `COMMIT` isolado e permanece visível no painel de observabilidade.
4. **Segurança com Privilégio Mínimo (RBAC) e Hardening da Aplicação:**
   - `RL_CAMPUSCRED_LEITURA` possui exclusivamente `SELECT` nas views e tabelas.
   - `RL_CAMPUSCRED_APP` herda leitura e recebe `EXECUTE` em `PKG_CAMPUSCRED` (`AUTHID DEFINER`) + escrita restrita apenas a `PRESENCA`, **bloqueando `INSERT`/`UPDATE`/`DELETE` diretos em `INSCRICAO`, `CERTIFICADO`, `AUDITORIA_INSCRICAO`, `LOG_ERRO`, `ATIVIDADE`, `PARTICIPANTE` e `SESSAO_CHAMADA`**.
   - A API aplica cabeçalhos de segurança HTTP (`CSP` com `script-src 'self'` sem handlers inline, `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`), mascaramento de CPF (LGPD), validação cruzada de presença por atividade e ocultação de detalhes internos em erros 500.
   - Nenhuma senha é versionada no Git (credenciais isoladas em `.env` ignorado e parâmetros validados com `DBMS_ASSERT` nos scripts DBA).
5. **Scripts 100% reexecutáveis e testados automaticamente:** A ordem `01` → `06` executa do zero tanto em banco vazio quanto já populado, com bateria automatizada de **12 testes** ([05_testes_automatizados.sql](../sql/05_testes_automatizados.sql)) validando fluxos felizes e todas as exceções (`-20001` a `-20007`, `NO_DATA_FOUND` e `ZERO_DIVIDE`).

---

## 4. Limitações Conhecidas e Evolução para Produção

| Limitação Atual | Impacto em Produção | Evolução Recomendada |
|---|---|---|
| **Sem autenticação/autorização HTTP (JWT/SSO)** | Qualquer usuário com acesso à interface seleciona qualquer participante para demonstração. | Integrar login institucional (OAuth2/OIDC do SUAP/IFSP) + sessões conectando com usuários dedicados vinculados às roles `RL_CAMPUSCRED_APP` e `RL_CAMPUSCRED_LEITURA`. |
| **Notificação de promoção apenas em tela/auditoria** | Participante promovido da fila de espera precisa consultar o sistema para saber da vaga. | Publicar evento assíncrono (Oracle AQ / fila externa) para envio automático de e-mail/WhatsApp ao promovido. |
| **Certificado apenas em registro/validação web** | Falta download de PDF oficial com assinatura digital e QR Code. | Gerar PDF sob demanda a partir de `VW_CERTIFICADOS_EMITIDOS` embutindo QR Code apontando para `/api/certificados/validar/{codigo}`. |
| **Crescimento contínuo de `AUDITORIA_INSCRICAO` e `LOG_ERRO`** | Ao longo de anos de eventos, tabelas de auditoria/log cresceriam indefinidamente. | Aplicar particionamento por intervalo de data (*Range Partitioning*) e política de expurgo/arquivamento anual. |
| **Reativação de inscrição cancelada preserva o mesmo `id_inscricao`** | Simplifica a `UNIQUE (id_atividade, id_participante)`, mas exige cuidado ao reabrir inscrições após chamadas já lançadas. | Em produção, avaliar tabela de histórico de ciclos ou limpar/versionar presenças anteriores em caso de reativação. |

**Cuidados com a reinicialização do banco:** o script `sql/01_ddl_drop_create.sql` remove as tabelas existentes com `DROP TABLE ... PURGE` antes de recriá-las. A reinicialização deve ser restrita ao ambiente de desenvolvimento ou demonstração, após verificar o esquema e a instância de destino. Para preservar dados existentes, faça backup e utilize migrações incrementais em vez de executar o DDL de recriação.

---

## 5. Papéis da Equipe (Dupla)

| Integrante | Prontuário | Responsabilidades Principais | Domínio para Defesa Oral |
|---|---|---|---|
| **Kayke Rodrigues** | `AQ3036804` | Modelagem 3FN, scripts DDL/dados/views (`01`–`03`), infraestrutura Oracle/Python e integração backend FastAPI | 100% do projeto (modelagem, SQL, PL/SQL, segurança e aplicação) |
| **Eduardo Silva** | `AQ3036995` | Pacote PL/SQL, trigger, testes automatizados, segurança (`04`–`06`), frontend web, revisão de documentação e slides | 100% do projeto (modelagem, SQL, PL/SQL, segurança e aplicação) |

---

## 6. Declaração de Uso de Inteligência Artificial

Em conformidade com as regras da disciplina:
- **Ferramenta utilizada:** Google Antigravity (assistente de desenvolvimento baseado em LLM).
- **Apoio complementar:** ChatGPT auxiliou na revisão documental dos cuidados com a reinicialização do banco, sem alterações no código ou execução dos testes.
- **Finalidades:** Apoio pontual na revisão de sintaxe SQL/PL/SQL, ajustes de interface web e revisão da documentação técnica.
- **Validação e autoria da equipe:** Todo o banco, regras de negócio, consultas, testes e integração foram executados, depurados e validados pela dupla no Oracle Database, com total compreensão do código para a defesa oral.
