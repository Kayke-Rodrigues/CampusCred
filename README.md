# CampusCred — Gestão de Eventos, Inscrições, Presença e Certificados do Campus

Projeto Final da disciplina **Banco de Dados 2 (ARQDBA2 – TSI)** — Profª Renata Maria Porto Vanni.

**Equipe:**
- **Kayke Rodrigues** — Prontuário `AQ3036804`
- **Eduardo Silva** — Prontuário `AQ3036995`

**Acesso Online (Deploy em Nuvem):**
- **Aplicação Web:** https://104-131-179-190.sslip.io
- **Documentação da API (Swagger):** https://104-131-179-190.sslip.io/docs
- **Infraestrutura em nuvem:** VPS Ubuntu (DigitalOcean) rodando Docker com **Oracle 23ai Free (`FREEPDB1`)** em rede privada, **FastAPI (`python-oracledb` thin mode)** e proxy reverso **Caddy** com HTTPS automático.

## Sobre o Problema

Em eventos acadêmicos do campus, o controle manual via planilhas gera superlotação de salas, choque de horários entre atividades simultâneas, perda de vagas quando há desistências e atraso ou inconsistência na emissão de certificados.

O **CampusCred** centraliza essas regras diretamente no **Oracle Database** (esquema dedicado `CAMPUSCRED`, modelagem 3FN + PL/SQL com controle de concorrência, fila de espera com promoção automática, auditoria via trigger e log autônomo de erros), expondo uma aplicação web em **Python + FastAPI + `python-oracledb` (modo thin)**.

## Estrutura do Projeto

```text
campuscred/
├── sql/
│   ├── 00_setup_schema.sql         # (DBA/SYS) Cria esquema próprio CAMPUSCRED no PDB
│   ├── 01_ddl_drop_create.sql      # DDL reexecutável: 10 tabelas 3FN, constraints e índices
│   ├── 02_dados_teste.sql          # Massa de dados realista da Semana de TSI
│   ├── 03_views_consultas.sql      # 3 views + 6 consultas (JOIN, agregação, subconsulta, OUTER JOIN, MINUS, UNION)
│   ├── 04_plsql_package.sql        # prc_registrar_log_erro + PKG_CAMPUSCRED (2 functions, 3 procedures) + Trigger
│   ├── 05_testes_automatizados.sql # Bateria automatizada de testes (fluxos felizes + todas as exceções)
│   └── 06_seguranca.sql            # Roles RL_CAMPUSCRED_LEITURA e RL_CAMPUSCRED_APP com privilégio mínimo
├── app/                            # Aplicação Web (FastAPI + HTML/CSS/JS)
├── docs/                           # DER conceitual/lógico, dicionário de dados, relatório técnico e guia de defesa
├── docker-compose.yml              # Ambiente alternativo com Oracle 23ai Free
├── .env.example                    # Modelo de configuração (sem senhas no Git)
└── requirements.txt                # Dependências Python
```

## Configuração do Ambiente

### 1. Variáveis de Ambiente
Copie `.env.example` para `.env` e preencha suas credenciais locais (o `.env` está no `.gitignore` e nunca deve ser commitado):

```powershell
Copy-Item .env.example .env
```

### 2. Banco de Dados Oracle
Compatível com **Oracle 21c XE** (`XEPDB1`) e **Oracle 23ai Free** (`FREEPDB1` via `docker compose up -d`).

Para criar o esquema dedicado `CAMPUSCRED` em uma instância Oracle local (como `SYSDBA`, passando a senha por parâmetro — sem gravar senha em arquivo):

```powershell
sqlplus / as sysdba @sql/00_setup_schema.sql XEPDB1 "SUA_SENHA_LOCAL"
```

## Ordem de Execução dos Scripts SQL (do zero)

Conectado ao esquema `CAMPUSCRED` (via SQL*Plus, SQL Developer ou script Python), execute rigorosamente nesta ordem:

1. `sql/01_ddl_drop_create.sql` — recria do zero as 10 tabelas, constraints e índices.
2. `sql/02_dados_teste.sql` — popula eventos, palestrantes, atividades, participantes, inscrições, sessões de chamada e presenças da Semana de TSI.
3. `sql/03_views_consultas.sql` — cria as 3 views analíticas e executa as 6 consultas SQL de negócio.
4. `sql/04_plsql_package.sql` — compila `prc_registrar_log_erro`, o pacote `PKG_CAMPUSCRED` e a trigger `TRG_INSCRICAO_AUDITORIA`.
5. `sql/05_testes_automatizados.sql` — executa testes automatizados cobrindo inscrições, fila de espera, conflito de horário, promoção automática no cancelamento, emissão de certificados (>= 75%), auditoria e persistência de erros em `LOG_ERRO`.
6. `sql/06_seguranca.sql` — cria as roles `RL_CAMPUSCRED_LEITURA` e `RL_CAMPUSCRED_APP` com privilégio mínimo (executar como `SYSDBA` no PDB passando o nome do container, ex.: `sqlplus / as sysdba @sql/06_seguranca.sql XEPDB1`).

Todos os scripts são **100% reexecutáveis do zero** sem erros.

## Executando a Aplicação Web (FastAPI + Frontend)

```powershell
# 1. Ativar ambiente virtual e instalar dependências (se ainda não fez)
python -m venv .venv
.\.venv\Scripts\pip.exe install -r requirements.txt

# 2. Testar conexão Oracle (python-oracledb thin mode)
.\.venv\Scripts\python.exe app\test_connection.py

# 3. Subir a aplicação web
.\.venv\Scripts\python.exe -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
```

Acesse no navegador: **http://127.0.0.1:8000** (documentação Swagger automática da API em **http://127.0.0.1:8000/docs**).

## Documentação (`docs/`)

- [01_der_e_normalizacao.md](docs/01_der_e_normalizacao.md) — DER conceitual/lógico (Mermaid) e justificativa 1FN → 2FN → 3FN.
- [der_conceitual_campuscred.png](docs/der_conceitual_campuscred.png) / [der_conceitual_campuscred.svg](docs/der_conceitual_campuscred.svg) — Imagem oficial do **DER Conceitual** (entidades, losangos e cardinalidades).
- [der_campuscred.png](docs/der_campuscred.png) / [der_campuscred.svg](docs/der_campuscred.svg) — Imagem oficial do **DER Lógico** (10 tabelas 3FN, PK/FK/UK e tipos Oracle).
- [02_dicionario_dados.md](docs/02_dicionario_dados.md) — Dicionário completo das 10 tabelas, 3 views e 12 índices justificados.
- [03_relatorio_tecnico.md](docs/03_relatorio_tecnico.md) — Problema, arquitetura, decisões técnicas, limitações, papéis da dupla e declaração de uso de IA.

### Atalhos Rápidos (Windows)
- `iniciar_site.bat` — Testa a conexão Oracle, sobe o servidor FastAPI e abre `http://127.0.0.1:8000` automaticamente.
- `resetar_demo.bat` — Restaura o banco para o cenário limpo da XV Semana de TSI em 2 segundos (usa `.env`, sem senhas hardcoded).
- `abrir_link_publico.bat` — Abre um túnel HTTPS temporário via Cloudflare Quick Tunnel (`trycloudflare.com`) para acessar o sistema de outra máquina/navegador durante a apresentação.
