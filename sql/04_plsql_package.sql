-- CampusCred | 04_plsql_package.sql
-- Propósito : Implementar as regras de negócio no Oracle Database via PL/SQL:
--               1. prc_registrar_log_erro (PRAGMA AUTONOMOUS_TRANSACTION)
--               2. PKG_CAMPUSCRED (2 functions + 3 procedures com controle de
--                  concorrência FOR UPDATE, cursores, exceções predefinidas e
--                  customizadas, RAISE_APPLICATION_ERROR e COMMIT/ROLLBACK)
--               3. TRG_INSCRICAO_AUDITORIA (Trigger DML AFTER INSERT/UPDATE)

SET SERVEROUTPUT ON
WHENEVER SQLERROR EXIT SQL.SQLCODE

PROMPT [1/4] Criando prc_registrar_log_erro (PRAGMA AUTONOMOUS_TRANSACTION)...

/*
 * Procedure : prc_registrar_log_erro
 * Propósito : Persistir erros e exceções de negócio na tabela LOG_ERRO em uma
 *             transação autônoma, garantindo que o registro sobreviva ao
 *             ROLLBACK da transação principal.
 * Parâmetros:
 *   p_origem        (IN) - Nome da procedure/function/trigger de origem
 *   p_codigo_erro   (IN) - Código numérico do erro (SQLCODE ou -20001..-20099)
 *   p_mensagem_erro (IN) - Descrição detalhada da falha (SQLERRM ou negócio)
 *   p_contexto      (IN) - Parâmetros/contexto da chamada que gerou o erro
 */
CREATE OR REPLACE PROCEDURE prc_registrar_log_erro (
    p_origem        IN log_erro.origem%TYPE,
    p_codigo_erro   IN log_erro.codigo_erro%TYPE,
    p_mensagem_erro IN VARCHAR2,
    p_contexto      IN VARCHAR2 DEFAULT NULL
) AUTHID DEFINER IS
    PRAGMA AUTONOMOUS_TRANSACTION;
BEGIN
    INSERT INTO log_erro (
        origem,
        codigo_erro,
        mensagem_erro,
        contexto,
        usuario_bd,
        ocorrido_em
    ) VALUES (
        SUBSTR(NVL(p_origem, 'DESCONHECIDA'), 1, 100),
        p_codigo_erro,
        SUBSTR(NVL(p_mensagem_erro, 'Erro sem mensagem'), 1, 4000),
        SUBSTR(p_contexto, 1, 1000),
        USER,
        SYSTIMESTAMP
    );

    COMMIT;
EXCEPTION
    WHEN OTHERS THEN
        ROLLBACK;
        RAISE;
END prc_registrar_log_erro;
/

PROMPT [2/4] Criando especificação e corpo do pacote PKG_CAMPUSCRED...

/*
 * Package   : PKG_CAMPUSCRED (Especificação)
 * Propósito : Centralizar todas as regras críticas de negócio do CampusCred:
 *             cálculo de frequência, detecção de conflito de horários,
 *             inscrição com fila de espera sob lock concorrente, cancelamento
 *             com promoção automática da fila e emissão em lote de certificados.
 */
CREATE OR REPLACE PACKAGE pkg_campuscred AUTHID DEFINER AS

    -- Códigos padronizados de erros de negócio (RAISE_APPLICATION_ERROR)
    c_err_atividade_inexistente CONSTANT PLS_INTEGER := -20001;
    c_err_participante_invalido CONSTANT PLS_INTEGER := -20002;
    c_err_ja_inscrito           CONSTANT PLS_INTEGER := -20003;
    c_err_conflito_horario      CONSTANT PLS_INTEGER := -20004;
    c_err_atividade_fechada     CONSTANT PLS_INTEGER := -20005;
    c_err_inscricao_invalida    CONSTANT PLS_INTEGER := -20006;
    c_err_sem_sessoes           CONSTANT PLS_INTEGER := -20007;

    /*
     * Function  : fnc_calcular_percentual_presenca
     * Propósito : Calcular o percentual de frequência (0 a 100) de uma
     *             inscrição com base nas sessões de chamada da atividade.
     *             Trata exceções predefinidas NO_DATA_FOUND e ZERO_DIVIDE.
     * Parâmetros: p_id_inscricao (IN) - ID da inscrição
     * Retorno   : NUMBER(5,2) com percentual arredondado em 2 casas decimais
     */
    FUNCTION fnc_calcular_percentual_presenca (
        p_id_inscricao IN inscricao.id_inscricao%TYPE
    ) RETURN NUMBER;

    /*
     * Function  : fnc_verificar_conflito_horario
     * Propósito : Verificar se o participante já possui outra inscrição
     *             CONFIRMADA em atividade cujo horário se sobrepõe ao da
     *             atividade informada.
     * Parâmetros: p_id_participante (IN) - ID do participante
     *             p_id_atividade    (IN) - ID da atividade desejada
     * Retorno   : ID da atividade conflitante (> 0) ou 0 se não houver choque
     */
    FUNCTION fnc_verificar_conflito_horario (
        p_id_participante IN participante.id_participante%TYPE,
        p_id_atividade    IN atividade.id_atividade%TYPE
    ) RETURN NUMBER;

    /*
     * Procedure : prc_inscrever_participante
     * Propósito : Inscrever um participante em uma atividade usando bloqueio
     *             pessimista (SELECT ... FOR UPDATE na linha da ATIVIDADE)
     *             para evitar overbooking em acessos concorrentes. Caso não
     *             haja vaga disponível, insere automaticamente em LISTA_ESPERA.
     * Parâmetros:
     *   p_id_atividade      (IN)  - ID da atividade
     *   p_id_participante   (IN)  - ID do participante
     *   p_id_inscricao      (OUT) - ID da inscrição criada/reativada
     *   p_status_resultante (OUT) - 'CONFIRMADA' ou 'LISTA_ESPERA'
     *   p_posicao_fila      (OUT) - Posição na fila (NULL se CONFIRMADA)
     */
    PROCEDURE prc_inscrever_participante (
        p_id_atividade      IN  atividade.id_atividade%TYPE,
        p_id_participante   IN  participante.id_participante%TYPE,
        p_id_inscricao      OUT inscricao.id_inscricao%TYPE,
        p_status_resultante OUT inscricao.status%TYPE,
        p_posicao_fila      OUT inscricao.posicao_fila%TYPE
    );

    /*
     * Procedure : prc_cancelar_inscricao
     * Propósito : Cancelar uma inscrição ativa e, caso libere vaga confirmada,
     *             promover automaticamente o primeiro elegível da LISTA_ESPERA
     *             (sem conflito de horário) e renumerar a fila restante.
     * Parâmetros:
     *   p_id_inscricao (IN)  - ID da inscrição a cancelar
     *   p_id_promovido (OUT) - ID da inscrição promovida (NULL se ninguém)
     *   p_mensagem     (OUT) - Mensagem descritiva do resultado da operação
     */
    PROCEDURE prc_cancelar_inscricao (
        p_id_inscricao IN  inscricao.id_inscricao%TYPE,
        p_id_promovido OUT inscricao.id_inscricao%TYPE,
        p_mensagem     OUT VARCHAR2
    );

    /*
     * Procedure : prc_emitir_certificados_atividade
     * Propósito : Percorrer via cursor explícito todas as inscrições
     *             CONFIRMADAS sem certificado de uma atividade, apurar a
     *             frequência via fnc_calcular_percentual_presenca e emitir
     *             certificados para quem atingiu percentual >= mínimo (75%).
     * Parâmetros:
     *   p_id_atividade  (IN)  - ID da atividade
     *   p_qtd_emitidos  (OUT) - Quantidade de certificados emitidos nesta execução
     *   p_qtd_ignorados (OUT) - Quantidade de inscritos abaixo do mínimo exigido
     */
    PROCEDURE prc_emitir_certificados_atividade (
        p_id_atividade  IN  atividade.id_atividade%TYPE,
        p_qtd_emitidos  OUT NUMBER,
        p_qtd_ignorados OUT NUMBER
    );

END pkg_campuscred;
/

CREATE OR REPLACE PACKAGE BODY pkg_campuscred AS

    -- Exceções definidas pelo usuário
    e_atividade_inexistente EXCEPTION;
    e_participante_invalido EXCEPTION;
    e_ja_inscrito           EXCEPTION;
    e_conflito_horario      EXCEPTION;
    e_atividade_fechada     EXCEPTION;
    e_inscricao_invalida    EXCEPTION;
    e_sem_sessoes           EXCEPTION;

    -- FUNCTION 1: fnc_calcular_percentual_presenca
    FUNCTION fnc_calcular_percentual_presenca (
        p_id_inscricao IN inscricao.id_inscricao%TYPE
    ) RETURN NUMBER IS
        v_id_atividade    inscricao.id_atividade%TYPE;
        v_total_sessoes   NUMBER;
        v_total_presencas NUMBER;
        v_percentual      NUMBER(5,2);
    BEGIN
        -- Dispara exceção predefinida NO_DATA_FOUND se a inscrição não existir
        SELECT id_atividade
          INTO v_id_atividade
          FROM inscricao
         WHERE id_inscricao = p_id_inscricao;

        SELECT COUNT(*)
          INTO v_total_sessoes
          FROM sessao_chamada
         WHERE id_atividade = v_id_atividade;

        SELECT COUNT(*)
          INTO v_total_presencas
          FROM presenca p
          JOIN sessao_chamada sc
            ON sc.id_sessao    = p.id_sessao
           AND sc.id_atividade = v_id_atividade
         WHERE p.id_inscricao  = p_id_inscricao
           AND p.presente      = 'S';

        -- Dispara exceção predefinida ZERO_DIVIDE caso a atividade não tenha sessões
        v_percentual := LEAST(100, ROUND((v_total_presencas / v_total_sessoes) * 100, 2));

        RETURN v_percentual;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RETURN 0;
        WHEN ZERO_DIVIDE THEN
            RETURN 0;
    END fnc_calcular_percentual_presenca;

    -- FUNCTION 2: fnc_verificar_conflito_horario
    FUNCTION fnc_verificar_conflito_horario (
        p_id_participante IN participante.id_participante%TYPE,
        p_id_atividade    IN atividade.id_atividade%TYPE
    ) RETURN NUMBER IS
        v_inicio         atividade.data_hora_inicio%TYPE;
        v_fim            atividade.data_hora_fim%TYPE;
        v_id_conflitante atividade.id_atividade%TYPE;
    BEGIN
        -- Busca janela de horário da atividade alvo (trata NO_DATA_FOUND)
        SELECT data_hora_inicio, data_hora_fim
          INTO v_inicio, v_fim
          FROM atividade
         WHERE id_atividade = p_id_atividade;

        -- Sobreposição de intervalos: inicio_A < fim_B AND fim_A > inicio_B
        SELECT a.id_atividade
          INTO v_id_conflitante
          FROM inscricao i
          JOIN atividade a
            ON a.id_atividade = i.id_atividade
         WHERE i.id_participante  = p_id_participante
           AND i.status           = 'CONFIRMADA'
           AND a.id_atividade    <> p_id_atividade
           AND a.status          <> 'CANCELADA'
           AND a.data_hora_inicio < v_fim
           AND a.data_hora_fim    > v_inicio
         ORDER BY a.id_atividade
         FETCH FIRST 1 ROW ONLY;

        RETURN v_id_conflitante;
    EXCEPTION
        WHEN NO_DATA_FOUND THEN
            RETURN 0;
    END fnc_verificar_conflito_horario;

    -- PROCEDURE 1: prc_inscrever_participante
    PROCEDURE prc_inscrever_participante (
        p_id_atividade      IN  atividade.id_atividade%TYPE,
        p_id_participante   IN  participante.id_participante%TYPE,
        p_id_inscricao      OUT inscricao.id_inscricao%TYPE,
        p_status_resultante OUT inscricao.status%TYPE,
        p_posicao_fila      OUT inscricao.posicao_fila%TYPE
    ) IS
        v_status_ativ    atividade.status%TYPE;
        v_vagas_totais   atividade.vagas_totais%TYPE;
        v_ativo_part     participante.ativo%TYPE;
        v_id_existente   inscricao.id_inscricao%TYPE;
        v_status_exist   inscricao.status%TYPE;
        v_id_conflito    atividade.id_atividade%TYPE;
        v_qtd_confirm    NUMBER;
        v_prox_fila      NUMBER;
        v_contexto       VARCHAR2(250);
    BEGIN
        v_contexto := 'id_atividade=' || NVL(TO_CHAR(p_id_atividade), 'NULL')
                   || ', id_participante=' || NVL(TO_CHAR(p_id_participante), 'NULL');

        -- 1. Lock pessimista na linha da atividade para serializar disputa de vagas
        BEGIN
            SELECT status, vagas_totais
              INTO v_status_ativ, v_vagas_totais
              FROM atividade
             WHERE id_atividade = p_id_atividade
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE e_atividade_inexistente;
        END;

        IF v_status_ativ <> 'ABERTA' THEN
            RAISE e_atividade_fechada;
        END IF;

        -- 2. Validação e lock do participante ativo (ordem de lock: ATIVIDADE -> PARTICIPANTE -> INSCRICAO)
        --    Evita race condition de duplo agendamento concorrente em atividades de mesmo horário
        BEGIN
            SELECT ativo
              INTO v_ativo_part
              FROM participante
             WHERE id_participante = p_id_participante
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE e_participante_invalido;
        END;

        IF v_ativo_part <> 'S' THEN
            RAISE e_participante_invalido;
        END IF;

        -- 3. Verifica inscrição prévia (ativa bloqueia; cancelada permite reativação)
        BEGIN
            SELECT id_inscricao, status
              INTO v_id_existente, v_status_exist
              FROM inscricao
             WHERE id_atividade    = p_id_atividade
               AND id_participante = p_id_participante;

            IF v_status_exist IN ('CONFIRMADA', 'LISTA_ESPERA') THEN
                RAISE e_ja_inscrito;
            END IF;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                v_id_existente := NULL;
                v_status_exist := NULL;
        END;

        -- 4. Verifica choque de horário com atividades já confirmadas
        v_id_conflito := fnc_verificar_conflito_horario(p_id_participante, p_id_atividade);
        IF v_id_conflito > 0 THEN
            RAISE e_conflito_horario;
        END IF;

        -- 5. Decide entre CONFIRMADA e LISTA_ESPERA sob proteção do FOR UPDATE
        SELECT COUNT(*)
          INTO v_qtd_confirm
          FROM inscricao
         WHERE id_atividade = p_id_atividade
           AND status       = 'CONFIRMADA';

        IF v_qtd_confirm < v_vagas_totais THEN
            p_status_resultante := 'CONFIRMADA';
            p_posicao_fila      := NULL;
        ELSE
            SELECT NVL(MAX(posicao_fila), 0) + 1
              INTO v_prox_fila
              FROM inscricao
             WHERE id_atividade = p_id_atividade
               AND status       = 'LISTA_ESPERA';

            p_status_resultante := 'LISTA_ESPERA';
            p_posicao_fila      := v_prox_fila;
        END IF;

        -- 6. Insere nova inscrição ou reativa inscrição previamente cancelada
        IF v_id_existente IS NULL THEN
            INSERT INTO inscricao (
                id_atividade,
                id_participante,
                status,
                posicao_fila,
                data_inscricao,
                data_atualizacao
            ) VALUES (
                p_id_atividade,
                p_id_participante,
                p_status_resultante,
                p_posicao_fila,
                SYSTIMESTAMP,
                SYSTIMESTAMP
            )
            RETURNING id_inscricao INTO p_id_inscricao;
        ELSE
            UPDATE inscricao
               SET status           = p_status_resultante,
                   posicao_fila     = p_posicao_fila,
                   data_inscricao   = SYSTIMESTAMP,
                   data_atualizacao = SYSTIMESTAMP
             WHERE id_inscricao = v_id_existente;

            p_id_inscricao := v_id_existente;
        END IF;

        COMMIT;
    EXCEPTION
        WHEN e_atividade_inexistente THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_INSCREVER_PARTICIPANTE',
                c_err_atividade_inexistente,
                'Atividade não encontrada para inscrição.',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_atividade_inexistente,
                'Atividade ' || p_id_atividade || ' não encontrada.'
            );

        WHEN e_atividade_fechada THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_INSCREVER_PARTICIPANTE',
                c_err_atividade_fechada,
                'Atividade não está aberta para inscrições (status=' || v_status_ativ || ').',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_atividade_fechada,
                'A atividade selecionada não está aberta para inscrições (status atual: ' || v_status_ativ || ').'
            );

        WHEN e_participante_invalido THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_INSCREVER_PARTICIPANTE',
                c_err_participante_invalido,
                'Participante inexistente ou inativo.',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_participante_invalido,
                'Participante ' || p_id_participante || ' não encontrado ou inativo no sistema.'
            );

        WHEN e_ja_inscrito THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_INSCREVER_PARTICIPANTE',
                c_err_ja_inscrito,
                'Participante já possui inscrição ativa (' || v_status_exist || ') nesta atividade.',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_ja_inscrito,
                'Participante já possui inscrição ativa (' || v_status_exist || ') nesta atividade.'
            );

        WHEN e_conflito_horario THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_INSCREVER_PARTICIPANTE',
                c_err_conflito_horario,
                'Conflito de horário detectado com a atividade confirmada ID=' || v_id_conflito || '.',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_conflito_horario,
                'Conflito de horário: participante já está confirmado na atividade ID ' || v_id_conflito || ' no mesmo período.'
            );

        WHEN OTHERS THEN
            DECLARE
                v_code NUMBER         := SQLCODE;
                v_msg  VARCHAR2(4000) := SQLERRM;
            BEGIN
                ROLLBACK;
                prc_registrar_log_erro(
                    'PKG_CAMPUSCRED.PRC_INSCREVER_PARTICIPANTE',
                    v_code,
                    v_msg,
                    v_contexto
                );
                RAISE;
            END;
    END prc_inscrever_participante;

    -- PROCEDURE 2: prc_cancelar_inscricao
    PROCEDURE prc_cancelar_inscricao (
        p_id_inscricao IN  inscricao.id_inscricao%TYPE,
        p_id_promovido OUT inscricao.id_inscricao%TYPE,
        p_mensagem     OUT VARCHAR2
    ) IS
        v_id_atividade   inscricao.id_atividade%TYPE;
        v_lock_ativ      atividade.id_atividade%TYPE;
        v_status_ant     inscricao.status%TYPE;
        v_nova_pos       NUMBER := 0;
        v_contexto       VARCHAR2(250);

        -- Cursor explícito ordenado para percorrer a fila de espera FIFO
        CURSOR c_fila (cp_id_atividade NUMBER) IS
            SELECT id_inscricao, id_participante
              FROM inscricao
             WHERE id_atividade = cp_id_atividade
               AND status       = 'LISTA_ESPERA'
             ORDER BY posicao_fila ASC, data_inscricao ASC;
    BEGIN
        v_contexto     := 'id_inscricao=' || NVL(TO_CHAR(p_id_inscricao), 'NULL');
        p_id_promovido := NULL;

        -- 1. Obtém atividade da inscrição para manter mesma ordem de lock (ATIVIDADE -> INSCRICAO) e evitar deadlock
        BEGIN
            SELECT id_atividade
              INTO v_id_atividade
              FROM inscricao
             WHERE id_inscricao = p_id_inscricao;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE e_inscricao_invalida;
        END;

        SELECT id_atividade
          INTO v_lock_ativ
          FROM atividade
         WHERE id_atividade = v_id_atividade
           FOR UPDATE;

        -- 2. Bloqueia e valida o status atual da inscrição
        BEGIN
            SELECT status
              INTO v_status_ant
              FROM inscricao
             WHERE id_inscricao = p_id_inscricao
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE e_inscricao_invalida;
        END;

        IF v_status_ant = 'CANCELADA' THEN
            RAISE e_inscricao_invalida;
        END IF;

        -- 3. Cancela a inscrição (dispara TRG_INSCRICAO_AUDITORIA)
        UPDATE inscricao
           SET status           = 'CANCELADA',
               posicao_fila     = NULL,
               data_atualizacao = SYSTIMESTAMP
         WHERE id_inscricao = p_id_inscricao;

        -- 4. Se liberou uma vaga CONFIRMADA, promove o primeiro da fila sem conflito de horário
        IF v_status_ant = 'CONFIRMADA' THEN
            FOR rec IN c_fila(v_id_atividade) LOOP
                IF fnc_verificar_conflito_horario(rec.id_participante, v_id_atividade) = 0 THEN
                    UPDATE inscricao
                       SET status           = 'CONFIRMADA',
                           posicao_fila     = NULL,
                           data_atualizacao = SYSTIMESTAMP
                     WHERE id_inscricao = rec.id_inscricao;

                    p_id_promovido := rec.id_inscricao;
                    EXIT;
                END IF;
            END LOOP;
        END IF;

        -- 5. Renumera a fila de espera restante para eliminar lacunas
        FOR rec_rest IN c_fila(v_id_atividade) LOOP
            v_nova_pos := v_nova_pos + 1;
            UPDATE inscricao
               SET posicao_fila = v_nova_pos
             WHERE id_inscricao = rec_rest.id_inscricao;
        END LOOP;

        IF p_id_promovido IS NOT NULL THEN
            p_mensagem := 'Inscrição ' || p_id_inscricao || ' cancelada. Inscrição '
                       || p_id_promovido || ' promovida automaticamente da fila de espera.';
        ELSE
            p_mensagem := 'Inscrição ' || p_id_inscricao || ' cancelada com sucesso (sem promoções pendentes na fila).';
        END IF;

        COMMIT;
    EXCEPTION
        WHEN e_inscricao_invalida THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_CANCELAR_INSCRICAO',
                c_err_inscricao_invalida,
                'Inscrição inexistente ou já cancelada.',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_inscricao_invalida,
                'Inscrição ' || p_id_inscricao || ' não encontrada ou já está cancelada.'
            );

        WHEN OTHERS THEN
            DECLARE
                v_code NUMBER         := SQLCODE;
                v_msg  VARCHAR2(4000) := SQLERRM;
            BEGIN
                ROLLBACK;
                prc_registrar_log_erro(
                    'PKG_CAMPUSCRED.PRC_CANCELAR_INSCRICAO',
                    v_code,
                    v_msg,
                    v_contexto
                );
                RAISE;
            END;
    END prc_cancelar_inscricao;

    -- PROCEDURE 3: prc_emitir_certificados_atividade
    PROCEDURE prc_emitir_certificados_atividade (
        p_id_atividade  IN  atividade.id_atividade%TYPE,
        p_qtd_emitidos  OUT NUMBER,
        p_qtd_ignorados OUT NUMBER
    ) IS
        v_status_ativ   atividade.status%TYPE;
        v_carga_horaria atividade.carga_horaria%TYPE;
        v_perc_minimo   atividade.percentual_min_cert%TYPE;
        v_total_sessoes NUMBER;
        v_perc_atual    NUMBER(5,2);
        v_codigo_val    certificado.codigo_validacao%TYPE;
        v_contexto      VARCHAR2(250);

        -- Cursor explícito: inscrições confirmadas da atividade ainda sem certificado
        CURSOR c_candidatos IS
            SELECT i.id_inscricao
              FROM inscricao i
             WHERE i.id_atividade = p_id_atividade
               AND i.status       = 'CONFIRMADA'
               AND NOT EXISTS (
                   SELECT 1
                     FROM certificado c
                    WHERE c.id_inscricao = i.id_inscricao
               )
             ORDER BY i.id_inscricao;
    BEGIN
        v_contexto      := 'id_atividade=' || NVL(TO_CHAR(p_id_atividade), 'NULL');
        p_qtd_emitidos  := 0;
        p_qtd_ignorados := 0;

        -- 1. Valida existência e bloqueia a atividade (serializa emissões simultâneas evitando ORA-00001)
        BEGIN
            SELECT status, carga_horaria, percentual_min_cert
              INTO v_status_ativ, v_carga_horaria, v_perc_minimo
              FROM atividade
             WHERE id_atividade = p_id_atividade
               FOR UPDATE;
        EXCEPTION
            WHEN NO_DATA_FOUND THEN
                RAISE e_atividade_inexistente;
        END;

        IF v_status_ativ = 'CANCELADA' THEN
            RAISE e_atividade_fechada;
        END IF;

        -- 2. Exige ao menos uma sessão de chamada registrada
        SELECT COUNT(*)
          INTO v_total_sessoes
          FROM sessao_chamada
         WHERE id_atividade = p_id_atividade;

        IF v_total_sessoes = 0 THEN
            RAISE e_sem_sessoes;
        END IF;

        -- 3. Itera sobre os candidatos via cursor e emite para frequência >= mínimo (padrão 75%)
        FOR rec IN c_candidatos LOOP
            v_perc_atual := fnc_calcular_percentual_presenca(rec.id_inscricao);

            IF v_perc_atual >= v_perc_minimo THEN
                v_codigo_val := 'CCR-'
                             || TO_CHAR(SYSDATE, 'YYYY') || '-'
                             || LPAD(p_id_atividade, 3, '0') || '-'
                             || LPAD(rec.id_inscricao, 5, '0') || '-'
                             || SUBSTR(RAWTOHEX(SYS_GUID()), 1, 6);

                INSERT INTO certificado (
                    id_inscricao,
                    codigo_validacao,
                    percentual_presenca,
                    carga_horaria,
                    emitido_em
                ) VALUES (
                    rec.id_inscricao,
                    v_codigo_val,
                    v_perc_atual,
                    v_carga_horaria,
                    SYSTIMESTAMP
                );

                p_qtd_emitidos := p_qtd_emitidos + 1;
            ELSE
                p_qtd_ignorados := p_qtd_ignorados + 1;
            END IF;
        END LOOP;

        COMMIT;
    EXCEPTION
        WHEN e_atividade_inexistente THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_EMITIR_CERTIFICADOS_ATIVIDADE',
                c_err_atividade_inexistente,
                'Atividade não encontrada para emissão de certificados.',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_atividade_inexistente,
                'Atividade ' || p_id_atividade || ' não encontrada.'
            );

        WHEN e_atividade_fechada THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_EMITIR_CERTIFICADOS_ATIVIDADE',
                c_err_atividade_fechada,
                'Não é permitido emitir certificados para atividade CANCELADA.',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_atividade_fechada,
                'Atividade ' || p_id_atividade || ' está CANCELADA e não permite emissão de certificados.'
            );

        WHEN e_sem_sessoes THEN
            ROLLBACK;
            prc_registrar_log_erro(
                'PKG_CAMPUSCRED.PRC_EMITIR_CERTIFICADOS_ATIVIDADE',
                c_err_sem_sessoes,
                'Não há sessões de chamada cadastradas para apuração de frequência.',
                v_contexto
            );
            RAISE_APPLICATION_ERROR(
                c_err_sem_sessoes,
                'Atividade ' || p_id_atividade || ' não possui sessões de chamada cadastradas para emitir certificados.'
            );

        WHEN OTHERS THEN
            DECLARE
                v_code NUMBER         := SQLCODE;
                v_msg  VARCHAR2(4000) := SQLERRM;
            BEGIN
                ROLLBACK;
                prc_registrar_log_erro(
                    'PKG_CAMPUSCRED.PRC_EMITIR_CERTIFICADOS_ATIVIDADE',
                    v_code,
                    v_msg,
                    v_contexto
                );
                RAISE;
            END;
    END prc_emitir_certificados_atividade;

END pkg_campuscred;
/

PROMPT [3/4] Criando trigger DML TRG_INSCRICAO_AUDITORIA...

/*
 * Trigger   : TRG_INSCRICAO_AUDITORIA
 * Propósito : Registrar automaticamente na tabela AUDITORIA_INSCRICAO toda
 *             nova inscrição (INSERT) e toda transição de status (UPDATE OF
 *             status), garantindo rastreabilidade completa inclusive nas
 *             promoções automáticas da lista de espera.
 */
CREATE OR REPLACE TRIGGER trg_inscricao_auditoria
    AFTER INSERT OR UPDATE OF status ON inscricao
    FOR EACH ROW
DECLARE
    v_obs auditoria_inscricao.observacao%TYPE;
BEGIN
    IF INSERTING THEN
        IF :NEW.status = 'LISTA_ESPERA' THEN
            v_obs := 'Nova inscrição inserida na lista de espera (posição ' || :NEW.posicao_fila || ').';
        ELSE
            v_obs := 'Nova inscrição registrada com status ' || :NEW.status || '.';
        END IF;

        INSERT INTO auditoria_inscricao (
            id_inscricao, operacao, status_anterior, status_novo, usuario_bd, registrado_em, observacao
        ) VALUES (
            :NEW.id_inscricao, 'INSERT', NULL, :NEW.status, USER, SYSTIMESTAMP, v_obs
        );

    ELSIF UPDATING THEN
        IF NVL(:OLD.status, '#') <> NVL(:NEW.status, '#') THEN
            IF :OLD.status = 'LISTA_ESPERA' AND :NEW.status = 'CONFIRMADA' THEN
                v_obs := 'Promoção automática da fila de espera para vaga confirmada.';
            ELSIF :NEW.status = 'CANCELADA' THEN
                v_obs := 'Cancelamento de inscrição (anterior: ' || :OLD.status || ').';
            ELSIF :OLD.status = 'CANCELADA' THEN
                v_obs := 'Reativação de inscrição para status ' || :NEW.status || '.';
            ELSE
                v_obs := 'Alteração de status de ' || :OLD.status || ' para ' || :NEW.status || '.';
            END IF;

            INSERT INTO auditoria_inscricao (
                id_inscricao, operacao, status_anterior, status_novo, usuario_bd, registrado_em, observacao
            ) VALUES (
                :NEW.id_inscricao, 'UPDATE', :OLD.status, :NEW.status, USER, SYSTIMESTAMP, v_obs
            );
        END IF;
    END IF;
END trg_inscricao_auditoria;
/

PROMPT [4/4] Validando compilação dos objetos PL/SQL (USER_ERRORS)...

DECLARE
    v_erros NUMBER;
    v_owner VARCHAR2(128) := SYS_CONTEXT('USERENV', 'CURRENT_SCHEMA');
BEGIN
    SELECT COUNT(*)
      INTO v_erros
      FROM all_errors
     WHERE owner = v_owner
       AND name IN ('PRC_REGISTRAR_LOG_ERRO', 'PKG_CAMPUSCRED', 'TRG_INSCRICAO_AUDITORIA');

    IF v_erros > 0 THEN
        FOR r IN (
            SELECT name, type, line, position, text
              FROM all_errors
             WHERE owner = v_owner
               AND name IN ('PRC_REGISTRAR_LOG_ERRO', 'PKG_CAMPUSCRED', 'TRG_INSCRICAO_AUDITORIA')
             ORDER BY name, sequence
        ) LOOP
            DBMS_OUTPUT.PUT_LINE('[ERRO] ' || r.name || ' (' || r.type || ') L' || r.line || ':' || r.position || ' -> ' || r.text);
        END LOOP;
        RAISE_APPLICATION_ERROR(-20999, 'Falha na compilação de ' || v_erros || ' erro(s) PL/SQL.');
    ELSE
        DBMS_OUTPUT.PUT_LINE('[OK] Todos os objetos PL/SQL compilados com ZERO erros no esquema ' || v_owner || '.');
    END IF;
END;
/

PROMPT [OK] 04_plsql_package.sql executado com sucesso.
