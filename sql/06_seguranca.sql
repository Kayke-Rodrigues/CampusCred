-- CampusCred | 06_seguranca.sql
-- Propósito : Implementar controle de acesso baseado em papéis (RBAC) com
--             privilégio mínimo e separação de perfis (leitura vs aplicação):
--               - RL_CAMPUSCRED_LEITURA : somente SELECT (BI / coordenação)
--               - RL_CAMPUSCRED_APP     : SELECT + EXECUTE em PKG_CAMPUSCRED +
--                                        escrita restrita a cadastros/chamada,
--                                        mantendo INSCRICAO, CERTIFICADO,
--                                        AUDITORIA_INSCRICAO e LOG_ERRO
--                                        protegidas contra escrita direta.
-- Uso       : sqlplus / as sysdba @sql/06_seguranca.sql XEPDB1
-- Segurança : ZERO senhas ou credenciais armazenadas neste arquivo.

SET SERVEROUTPUT ON
SET VERIFY OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

DEFINE v_pdb = '&1'

DECLARE
    v_pdb_seguro VARCHAR2(128);
BEGIN
    v_pdb_seguro := DBMS_ASSERT.SIMPLE_SQL_NAME('&v_pdb');
    EXECUTE IMMEDIATE 'ALTER SESSION SET CONTAINER = ' || v_pdb_seguro;
END;
/

PROMPT [1/3] Criando/recriando roles RL_CAMPUSCRED_LEITURA e RL_CAMPUSCRED_APP...

DECLARE
    PROCEDURE criar_role_seguro(p_role IN VARCHAR2) IS
        v_existe      NUMBER;
        v_role_segura VARCHAR2(128);
    BEGIN
        v_role_segura := DBMS_ASSERT.SIMPLE_SQL_NAME(p_role);

        SELECT COUNT(*)
          INTO v_existe
          FROM dba_roles
         WHERE role = UPPER(v_role_segura);

        IF v_existe = 0 THEN
            EXECUTE IMMEDIATE 'CREATE ROLE ' || v_role_segura;
            DBMS_OUTPUT.PUT_LINE('[OK] Role ' || UPPER(v_role_segura) || ' criada.');
        ELSE
            DBMS_OUTPUT.PUT_LINE('[OK] Role ' || UPPER(v_role_segura) || ' já existente (atualizando grants).');
        END IF;
    END;
BEGIN
    criar_role_seguro('RL_CAMPUSCRED_LEITURA');
    criar_role_seguro('RL_CAMPUSCRED_APP');
END;
/

PROMPT [2/3] Concedendo privilégios mínimos para RL_CAMPUSCRED_LEITURA...

-- Leitura nas 3 views analíticas
GRANT SELECT ON campuscred.vw_atividades_lotacao       TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.vw_frequencia_participantes TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.vw_certificados_emitidos    TO rl_campuscred_leitura;

-- Leitura nas 10 tabelas (sem INSERT, UPDATE, DELETE ou EXECUTE)
GRANT SELECT ON campuscred.evento              TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.palestrante         TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.atividade           TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.participante        TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.inscricao           TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.sessao_chamada      TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.presenca            TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.certificado         TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.auditoria_inscricao TO rl_campuscred_leitura;
GRANT SELECT ON campuscred.log_erro            TO rl_campuscred_leitura;

PROMPT [3/3] Concedendo privilégios mínimos para RL_CAMPUSCRED_APP...

-- Herda leitura controlada e adiciona somente execução da regra encapsulada em PL/SQL
GRANT rl_campuscred_leitura TO rl_campuscred_app;
GRANT EXECUTE ON campuscred.pkg_campuscred TO rl_campuscred_app;

-- Escrita estritamente mínima: apenas lançamento de chamada (PRESENCA).
-- Nota: INSCRICAO, CERTIFICADO, AUDITORIA_INSCRICAO, LOG_ERRO, ATIVIDADE,
--       PARTICIPANTE e SESSAO_CHAMADA NÃO recebem DML direto pela aplicação -
--       toda inscrição/cancelamento/certificado passa exclusivamente por PKG_CAMPUSCRED (AUTHID DEFINER)!
GRANT INSERT, UPDATE ON campuscred.presenca TO rl_campuscred_app;

-- Revoga privilégios excedentes caso existam de execuções anteriores
DECLARE
    PROCEDURE revoke_se_existir(p_priv IN VARCHAR2, p_tab IN VARCHAR2) IS
    BEGIN
        EXECUTE IMMEDIATE 'REVOKE ' || p_priv || ' ON campuscred.' || p_tab || ' FROM rl_campuscred_app';
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE <> -1927 THEN
                RAISE;
            END IF;
    END;
BEGIN
    revoke_se_existir('INSERT, UPDATE', 'participante');
    revoke_se_existir('INSERT, UPDATE', 'sessao_chamada');
END;
/

-- Modelo de criação de usuários operacionais (executar fora do Git com senha
-- gerenciada por variável de ambiente / cofre - NUNCA versionar senhas):
--
--   CREATE USER usr_campuscred_leitura IDENTIFIED BY "<SENHA_FORTE>"
--          DEFAULT TABLESPACE users QUOTA 0 ON users;
--   GRANT CREATE SESSION, rl_campuscred_leitura TO usr_campuscred_leitura;
--
--   CREATE USER usr_campuscred_app IDENTIFIED BY "<SENHA_FORTE>"
--          DEFAULT TABLESPACE users QUOTA 0 ON users;
--   GRANT CREATE SESSION, rl_campuscred_app TO usr_campuscred_app;

PROMPT [Auditoria] Privilégios concedidos às roles RL_CAMPUSCRED_LEITURA e RL_CAMPUSCRED_APP
SELECT grantee, table_name, privilege
  FROM dba_tab_privs
 WHERE grantee IN ('RL_CAMPUSCRED_LEITURA', 'RL_CAMPUSCRED_APP')
   AND owner = 'CAMPUSCRED'
 ORDER BY grantee, table_name, privilege;

PROMPT [OK] 06_seguranca.sql executado com sucesso.
EXIT 0
