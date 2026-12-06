-- CampusCred (Esquema CAMPUSCRED) | 00_setup_schema.sql
-- Propósito : Criar (ou atualizar) o esquema dedicado CAMPUSCRED no PDB Oracle
--             com os privilégios mínimos necessários para os objetos do projeto.
-- Uso       : sqlplus / as sysdba @sql/00_setup_schema.sql XEPDB1 "<SENHA>"
-- Observação: Nenhuma senha é armazenada neste script; ela é recebida via &2.

SET SERVEROUTPUT ON
SET VERIFY OFF
WHENEVER SQLERROR EXIT SQL.SQLCODE

DEFINE v_pdb   = '&1'
DEFINE v_senha = '&2'

DECLARE
    v_pdb_seguro VARCHAR2(128);
    v_senha_raw  VARCHAR2(128) := '&v_senha';
BEGIN
    -- Valida nome do PDB contra injeção em SQL dinâmico
    v_pdb_seguro := DBMS_ASSERT.SIMPLE_SQL_NAME('&v_pdb');

    -- Rejeita senha vazia ou contendo aspas duplas (quebra delimitador de senha Oracle)
    IF v_senha_raw IS NULL OR LENGTH(v_senha_raw) < 8 OR INSTR(v_senha_raw, '"') > 0 THEN
        RAISE_APPLICATION_ERROR(
            -20900,
            'Senha inválida: informe ao menos 8 caracteres e não utilize aspas duplas (").'
        );
    END IF;

    EXECUTE IMMEDIATE 'ALTER SESSION SET CONTAINER = ' || v_pdb_seguro;
END;
/

DECLARE
    v_existe    NUMBER;
    v_senha_raw VARCHAR2(128) := '&v_senha';
BEGIN
    SELECT COUNT(*)
      INTO v_existe
      FROM dba_users
     WHERE username = 'CAMPUSCRED';

    IF v_existe = 0 THEN
        EXECUTE IMMEDIATE 'CREATE USER campuscred IDENTIFIED BY "' || v_senha_raw || '" '
                       || 'DEFAULT TABLESPACE users '
                       || 'TEMPORARY TABLESPACE temp '
                       || 'QUOTA UNLIMITED ON users';
        DBMS_OUTPUT.PUT_LINE('[OK] Usuário CAMPUSCRED criado em &v_pdb.');
    ELSE
        EXECUTE IMMEDIATE 'ALTER USER campuscred IDENTIFIED BY "' || v_senha_raw || '" ACCOUNT UNLOCK';
        EXECUTE IMMEDIATE 'ALTER USER campuscred QUOTA UNLIMITED ON users';
        DBMS_OUTPUT.PUT_LINE('[OK] Usuário CAMPUSCRED já existia; senha e quota atualizadas em &v_pdb.');
    END IF;
END;
/

GRANT CREATE SESSION,
      CREATE TABLE,
      CREATE VIEW,
      CREATE SEQUENCE,
      CREATE PROCEDURE,
      CREATE TRIGGER
   TO campuscred;

PROMPT [OK] Privilégios do esquema CAMPUSCRED concedidos com sucesso.
EXIT 0
