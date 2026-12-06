-- CampusCred | 05_testes_automatizados.sql
-- Propósito : Bateria automatizada de testes PL/SQL validando todos os fluxos
--             felizes e forçando todas as exceções predefinidas e customizadas,
--             verificando ainda a trigger de auditoria e o log autônomo de erros.
-- Pré-req   : Executar após 01_ddl_drop_create.sql, 02_dados_teste.sql,
--             03_views_consultas.sql e 04_plsql_package.sql.

SET SERVEROUTPUT ON SIZE UNLIMITED
WHENEVER SQLERROR EXIT SQL.SQLCODE

PROMPT Executando bateria automatizada de 12 testes do CampusCred...

DECLARE
    v_passados      NUMBER := 0;
    v_falhos        NUMBER := 0;

    v_id_insc_p4    inscricao.id_inscricao%TYPE;
    v_id_insc_p5    inscricao.id_inscricao%TYPE;
    v_id_tmp        inscricao.id_inscricao%TYPE;
    v_status        inscricao.status%TYPE;
    v_pos_fila      inscricao.posicao_fila%TYPE;
    v_id_promovido  inscricao.id_inscricao%TYPE;
    v_msg           VARCHAR2(400);
    v_emitidos      NUMBER;
    v_ignorados     NUMBER;
    v_perc          NUMBER(5,2);
    v_conflito      NUMBER;
    v_cnt_audit     NUMBER;
    v_cnt_log_antes NUMBER;
    v_cnt_log_dep   NUMBER;

    PROCEDURE registrar_ok(p_nome IN VARCHAR2, p_detalhe IN VARCHAR2) IS
    BEGIN
        v_passados := v_passados + 1;
        DBMS_OUTPUT.PUT_LINE('[PASS] ' || p_nome || ' -> ' || p_detalhe);
    END;

    PROCEDURE registrar_falha(p_nome IN VARCHAR2, p_detalhe IN VARCHAR2) IS
    BEGIN
        v_falhos := v_falhos + 1;
        DBMS_OUTPUT.PUT_LINE('[FAIL] ' || p_nome || ' -> ' || p_detalhe);
    END;
BEGIN
    -- TESTE 1: Inscrição com vaga disponível (Atividade 1: 3/4 -> 4/4 CONFIRMADA)
    pkg_campuscred.prc_inscrever_participante(1, 4, v_id_insc_p4, v_status, v_pos_fila);

    SELECT COUNT(*) INTO v_cnt_audit
      FROM auditoria_inscricao
     WHERE id_inscricao = v_id_insc_p4
       AND operacao     = 'INSERT'
       AND status_novo  = 'CONFIRMADA';

    IF v_status = 'CONFIRMADA' AND v_pos_fila IS NULL AND v_cnt_audit = 1 THEN
        registrar_ok('T01 Inscrição CONFIRMADA + Trigger INSERT',
                     'id_inscricao=' || v_id_insc_p4 || ', status=' || v_status || ', auditoria=OK');
    ELSE
        registrar_falha('T01 Inscrição CONFIRMADA + Trigger INSERT',
                        'status=' || v_status || ', pos=' || NVL(TO_CHAR(v_pos_fila), 'NULL') || ', audit=' || v_cnt_audit);
    END IF;

    -- TESTE 2: Atividade lotada -> entrada automática na LISTA_ESPERA (pos 1)
    pkg_campuscred.prc_inscrever_participante(1, 5, v_id_insc_p5, v_status, v_pos_fila);

    IF v_status = 'LISTA_ESPERA' AND v_pos_fila = 1 THEN
        registrar_ok('T02 Inscrição em LISTA_ESPERA automática',
                     'id_inscricao=' || v_id_insc_p5 || ', status=' || v_status || ', posicao=' || v_pos_fila);
    ELSE
        registrar_falha('T02 Inscrição em LISTA_ESPERA automática',
                        'Esperado LISTA_ESPERA/1, obtido ' || v_status || '/' || NVL(TO_CHAR(v_pos_fila), 'NULL'));
    END IF;

    -- TESTE 3: Exceção -20003 (Inscrição duplicada) + persistência em LOG_ERRO
    SELECT COUNT(*) INTO v_cnt_log_antes FROM log_erro;
    BEGIN
        pkg_campuscred.prc_inscrever_participante(1, 4, v_id_tmp, v_status, v_pos_fila);
        registrar_falha('T03 Exceção -20003 (Duplicidade)', 'Deveria ter lançado ORA-20003');
    EXCEPTION
        WHEN OTHERS THEN
            SELECT COUNT(*) INTO v_cnt_log_dep FROM log_erro;
            IF SQLCODE = -20003 AND v_cnt_log_dep = v_cnt_log_antes + 1 THEN
                registrar_ok('T03 Exceção -20003 (Duplicidade + LOG_ERRO)', SQLERRM);
            ELSE
                registrar_falha('T03 Exceção -20003 (Duplicidade)', 'SQLCODE=' || SQLCODE || ', logs=' || v_cnt_log_dep);
            END IF;
    END;

    -- TESTE 4: Exceção -20004 (Conflito de horário: P1 na Ativ 2 tenta Ativ 3)
    SELECT COUNT(*) INTO v_cnt_log_antes FROM log_erro;
    BEGIN
        pkg_campuscred.prc_inscrever_participante(3, 1, v_id_tmp, v_status, v_pos_fila);
        registrar_falha('T04 Exceção -20004 (Conflito de horário)', 'Deveria ter lançado ORA-20004');
    EXCEPTION
        WHEN OTHERS THEN
            SELECT COUNT(*) INTO v_cnt_log_dep FROM log_erro;
            IF SQLCODE = -20004 AND v_cnt_log_dep = v_cnt_log_antes + 1 THEN
                registrar_ok('T04 Exceção -20004 (Conflito de horário + LOG_ERRO)', SQLERRM);
            ELSE
                registrar_falha('T04 Exceção -20004 (Conflito de horário)', 'SQLCODE=' || SQLCODE);
            END IF;
    END;

    -- TESTE 5: Exceção -20005 (Atividade ENCERRADA: ID 5)
    BEGIN
        pkg_campuscred.prc_inscrever_participante(5, 4, v_id_tmp, v_status, v_pos_fila);
        registrar_falha('T05 Exceção -20005 (Atividade encerrada)', 'Deveria ter lançado ORA-20005');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20005 THEN
                registrar_ok('T05 Exceção -20005 (Atividade encerrada)', SQLERRM);
            ELSE
                registrar_falha('T05 Exceção -20005 (Atividade encerrada)', 'SQLCODE=' || SQLCODE);
            END IF;
    END;

    -- TESTE 6: Exceção -20002 (Participante inativo: ID 10)
    BEGIN
        pkg_campuscred.prc_inscrever_participante(4, 10, v_id_tmp, v_status, v_pos_fila);
        registrar_falha('T06 Exceção -20002 (Participante inativo)', 'Deveria ter lançado ORA-20002');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20002 THEN
                registrar_ok('T06 Exceção -20002 (Participante inativo)', SQLERRM);
            ELSE
                registrar_falha('T06 Exceção -20002 (Participante inativo)', 'SQLCODE=' || SQLCODE);
            END IF;
    END;

    -- TESTE 7: Exceção -20001 (Atividade inexistente via NO_DATA_FOUND)
    BEGIN
        pkg_campuscred.prc_inscrever_participante(99999, 1, v_id_tmp, v_status, v_pos_fila);
        registrar_falha('T07 Exceção -20001 (Atividade inexistente)', 'Deveria ter lançado ORA-20001');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20001 THEN
                registrar_ok('T07 Exceção -20001 (Atividade inexistente)', SQLERRM);
            ELSE
                registrar_falha('T07 Exceção -20001 (Atividade inexistente)', 'SQLCODE=' || SQLCODE);
            END IF;
    END;

    -- TESTE 8: Cancelamento + Promoção automática da fila + Trigger UPDATE
    pkg_campuscred.prc_cancelar_inscricao(v_id_insc_p4, v_id_promovido, v_msg);

    SELECT status, posicao_fila
      INTO v_status, v_pos_fila
      FROM inscricao
     WHERE id_inscricao = v_id_insc_p5;

    SELECT COUNT(*) INTO v_cnt_audit
      FROM auditoria_inscricao
     WHERE id_inscricao    = v_id_insc_p5
       AND operacao        = 'UPDATE'
       AND status_anterior = 'LISTA_ESPERA'
       AND status_novo     = 'CONFIRMADA';

    IF v_id_promovido = v_id_insc_p5 AND v_status = 'CONFIRMADA' AND v_pos_fila IS NULL AND v_cnt_audit = 1 THEN
        registrar_ok('T08 Cancelamento + Promoção automática + Trigger UPDATE', v_msg);
    ELSE
        registrar_falha('T08 Cancelamento + Promoção automática + Trigger UPDATE',
                        'promovido=' || NVL(TO_CHAR(v_id_promovido), 'NULL') || ', status=' || v_status || ', audit=' || v_cnt_audit);
    END IF;

    -- TESTE 9: Exceção -20006 (Cancelar inscrição já cancelada)
    BEGIN
        pkg_campuscred.prc_cancelar_inscricao(v_id_insc_p4, v_id_promovido, v_msg);
        registrar_falha('T09 Exceção -20006 (Inscrição já cancelada)', 'Deveria ter lançado ORA-20006');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20006 THEN
                registrar_ok('T09 Exceção -20006 (Inscrição já cancelada)', SQLERRM);
            ELSE
                registrar_falha('T09 Exceção -20006 (Inscrição já cancelada)', 'SQLCODE=' || SQLCODE);
            END IF;
    END;

    -- TESTE 10: Functions isoladas (frequência 100%/75%/50%/0% e conflitos)
    v_perc     := pkg_campuscred.fnc_calcular_percentual_presenca(1); -- P1 Ativ 1 = 100%
    v_conflito := pkg_campuscred.fnc_verificar_conflito_horario(1, 3); -- P1 tem Ativ 2 conflitando com Ativ 3

    IF v_perc = 100
       AND pkg_campuscred.fnc_calcular_percentual_presenca(2) = 75
       AND pkg_campuscred.fnc_calcular_percentual_presenca(3) = 50
       AND pkg_campuscred.fnc_calcular_percentual_presenca(11) = 0     -- Ativ 4 sem sessões (ZERO_DIVIDE tratado)
       AND pkg_campuscred.fnc_calcular_percentual_presenca(99999) = 0  -- Inexistente (NO_DATA_FOUND tratado)
       AND v_conflito = 2
       AND pkg_campuscred.fnc_verificar_conflito_horario(8, 3) = 0
    THEN
        registrar_ok('T10 Functions (percentual + conflito + ZERO_DIVIDE/NO_DATA_FOUND)',
                     '100%, 75%, 50%, 0% e detecção de conflito ID=2 validados.');
    ELSE
        registrar_falha('T10 Functions', 'perc1=' || v_perc || ', conflito=' || v_conflito);
    END IF;

    -- TESTE 11: Emissão de certificados via cursor (>= 75%) + idempotência
    -- Atividade 1: P1 (100% -> emite), P2 (75% -> emite), P3 (50% -> ignora), P5 (0% -> ignora)
    pkg_campuscred.prc_emitir_certificados_atividade(1, v_emitidos, v_ignorados);

    IF v_emitidos = 2 AND v_ignorados = 2 THEN
        -- Segunda execução não deve duplicar certificados já emitidos
        pkg_campuscred.prc_emitir_certificados_atividade(1, v_emitidos, v_ignorados);
        IF v_emitidos = 0 AND v_ignorados = 2 THEN
            registrar_ok('T11 Emissão de certificados >= 75% + Idempotência',
                         '1ª chamada: 2 emitidos / 2 ignorados; 2ª chamada: 0 duplicados.');
        ELSE
            registrar_falha('T11 Idempotência de certificados',
                            '2ª chamada esperada 0/2, obtido ' || v_emitidos || '/' || v_ignorados);
        END IF;
    ELSE
        registrar_falha('T11 Emissão de certificados >= 75%',
                        'Esperado 2 emitidos e 2 ignorados, obtido ' || v_emitidos || '/' || v_ignorados);
    END IF;

    -- TESTE 12: Exceção -20007 (Emitir certificados sem sessões de chamada: Ativ 6)
    BEGIN
        pkg_campuscred.prc_emitir_certificados_atividade(6, v_emitidos, v_ignorados);
        registrar_falha('T12 Exceção -20007 (Atividade sem sessões)', 'Deveria ter lançado ORA-20007');
    EXCEPTION
        WHEN OTHERS THEN
            IF SQLCODE = -20007 THEN
                registrar_ok('T12 Exceção -20007 (Atividade sem sessões)', SQLERRM);
            ELSE
                registrar_falha('T12 Exceção -20007 (Atividade sem sessões)', 'SQLCODE=' || SQLCODE);
            END IF;
    END;

    -- RESUMO FINAL
    DBMS_OUTPUT.PUT_LINE('=========================================================================');
    DBMS_OUTPUT.PUT_LINE('RESUMO DOS TESTES: ' || v_passados || ' APROVADOS | ' || v_falhos || ' FALHOS');
    DBMS_OUTPUT.PUT_LINE('=========================================================================');

    IF v_falhos > 0 THEN
        RAISE_APPLICATION_ERROR(-20998, v_falhos || ' teste(s) falharam na bateria automatizada.');
    END IF;
END;
/

PROMPT [Auditoria] Verificação da AUDITORIA_INSCRICAO (gerada pela Trigger)
SELECT id_auditoria, id_inscricao, operacao, status_anterior, status_novo, observacao
  FROM auditoria_inscricao
 ORDER BY id_auditoria;

PROMPT [Log de Erros] Verificação da LOG_ERRO (persistida via Autonomous Transaction)
SELECT id_log, origem, codigo_erro, SUBSTR(mensagem_erro, 1, 70) AS mensagem_resumo
  FROM log_erro
 ORDER BY id_log;

PROMPT [OK] 05_testes_automatizados.sql concluído com 100% de aprovação.
