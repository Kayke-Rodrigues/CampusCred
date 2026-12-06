-- CampusCred | 03_views_consultas.sql
-- Propósito : Criar as 3 views analíticas do sistema e executar 6 consultas
--             SQL de negócio cobrindo JOIN, agregação (GROUP BY/HAVING),
--             subconsultas (escalar e EXISTS), LEFT OUTER JOIN, MINUS e UNION.

SET PAGESIZE 100
SET LINESIZE 200
WHENEVER SQLERROR EXIT SQL.SQLCODE

PROMPT [1/2] Criando as 3 views do CampusCred...

-- VIEW 1: VW_ATIVIDADES_LOTACAO
-- Panorama em tempo real de vagas, confirmados, lista de espera e ocupação (%)
CREATE OR REPLACE VIEW vw_atividades_lotacao AS
SELECT
    e.id_evento,
    e.nome                                                    AS nome_evento,
    a.id_atividade,
    a.titulo                                                  AS titulo_atividade,
    a.tipo                                                    AS tipo_atividade,
    a.local_sala,
    a.data_hora_inicio,
    a.data_hora_fim,
    a.carga_horaria,
    a.status                                                  AS status_atividade,
    p.nome                                                    AS nome_palestrante,
    a.vagas_totais,
    COUNT(CASE WHEN i.status = 'CONFIRMADA'   THEN 1 END)     AS qtd_confirmados,
    COUNT(CASE WHEN i.status = 'LISTA_ESPERA' THEN 1 END)     AS qtd_lista_espera,
    a.vagas_totais - COUNT(CASE WHEN i.status = 'CONFIRMADA' THEN 1 END)
                                                              AS vagas_disponiveis,
    ROUND(
        (COUNT(CASE WHEN i.status = 'CONFIRMADA' THEN 1 END) / a.vagas_totais) * 100,
        2
    )                                                         AS taxa_ocupacao_pct
FROM atividade a
JOIN evento e
  ON e.id_evento = a.id_evento
JOIN palestrante p
  ON p.id_palestrante = a.id_palestrante
LEFT OUTER JOIN inscricao i
  ON i.id_atividade = a.id_atividade
GROUP BY
    e.id_evento,
    e.nome,
    a.id_atividade,
    a.titulo,
    a.tipo,
    a.local_sala,
    a.data_hora_inicio,
    a.data_hora_fim,
    a.carga_horaria,
    a.status,
    p.nome,
    a.vagas_totais;

-- VIEW 2: VW_FREQUENCIA_PARTICIPANTES
-- Apuração de sessões, presenças, percentual de frequência e elegibilidade
CREATE OR REPLACE VIEW vw_frequencia_participantes AS
SELECT
    i.id_inscricao,
    a.id_atividade,
    a.titulo                                                  AS titulo_atividade,
    a.percentual_min_cert,
    pt.id_participante,
    pt.nome                                                   AS nome_participante,
    pt.prontuario_cpf,
    pt.tipo_vinculo,
    i.status                                                  AS status_inscricao,
    (SELECT COUNT(*)
       FROM sessao_chamada sc
      WHERE sc.id_atividade = a.id_atividade)                 AS total_sessoes,
    COUNT(CASE WHEN pr.presente = 'S' AND sc_pr.id_sessao IS NOT NULL THEN 1 END)
                                                              AS total_presencas,
    CASE
        WHEN (SELECT COUNT(*)
                FROM sessao_chamada sc
               WHERE sc.id_atividade = a.id_atividade) = 0 THEN 0
        ELSE ROUND(
            (COUNT(CASE WHEN pr.presente = 'S' AND sc_pr.id_sessao IS NOT NULL THEN 1 END)
             / (SELECT COUNT(*)
                  FROM sessao_chamada sc
                 WHERE sc.id_atividade = a.id_atividade)) * 100,
            2
        )
    END                                                       AS percentual_presenca,
    CASE
        WHEN i.status = 'CONFIRMADA'
         AND (SELECT COUNT(*)
                FROM sessao_chamada sc
               WHERE sc.id_atividade = a.id_atividade) > 0
         AND ROUND(
                (COUNT(CASE WHEN pr.presente = 'S' AND sc_pr.id_sessao IS NOT NULL THEN 1 END)
                 / (SELECT COUNT(*)
                      FROM sessao_chamada sc
                     WHERE sc.id_atividade = a.id_atividade)) * 100,
                2
             ) >= a.percentual_min_cert
        THEN 'S'
        ELSE 'N'
    END                                                       AS elegivel_certificado
FROM inscricao i
JOIN atividade a
  ON a.id_atividade = i.id_atividade
JOIN participante pt
  ON pt.id_participante = i.id_participante
LEFT OUTER JOIN presenca pr
  ON pr.id_inscricao = i.id_inscricao
LEFT OUTER JOIN sessao_chamada sc_pr
  ON sc_pr.id_sessao    = pr.id_sessao
 AND sc_pr.id_atividade = a.id_atividade
GROUP BY
    i.id_inscricao,
    a.id_atividade,
    a.titulo,
    a.percentual_min_cert,
    pt.id_participante,
    pt.nome,
    pt.prontuario_cpf,
    pt.tipo_vinculo,
    i.status;

-- VIEW 3: VW_CERTIFICADOS_EMITIDOS
-- Consulta consolidada para emissão e validação pública de certificados
CREATE OR REPLACE VIEW vw_certificados_emitidos AS
SELECT
    c.id_certificado,
    c.codigo_validacao,
    c.emitido_em,
    c.percentual_presenca,
    c.carga_horaria,
    pt.id_participante,
    pt.nome                AS nome_participante,
    pt.prontuario_cpf,
    pt.email               AS email_participante,
    e.nome                 AS nome_evento,
    a.id_atividade,
    a.titulo               AS titulo_atividade,
    a.tipo                 AS tipo_atividade,
    pl.nome                AS nome_palestrante
FROM certificado c
JOIN inscricao i
  ON i.id_inscricao = c.id_inscricao
JOIN participante pt
  ON pt.id_participante = i.id_participante
JOIN atividade a
  ON a.id_atividade = i.id_atividade
JOIN evento e
  ON e.id_evento = a.id_evento
JOIN palestrante pl
  ON pl.id_palestrante = a.id_palestrante;

PROMPT [OK] 3 views criadas com sucesso.

PROMPT [2/2] Executando as 6 consultas SQL de negócio...

-- CONSULTA 1 (JOIN + Agregação GROUP BY + HAVING)
-- Atividades com maior procura (taxa de ocupação >= 50%), exibindo confirmados
-- e lista de espera.
PROMPT [Consulta 1] Atividades com taxa de ocupação >= 50% (JOIN + GROUP BY + HAVING)
SELECT
    a.id_atividade,
    a.titulo,
    a.vagas_totais,
    COUNT(CASE WHEN i.status = 'CONFIRMADA'   THEN 1 END) AS confirmados,
    COUNT(CASE WHEN i.status = 'LISTA_ESPERA' THEN 1 END) AS fila_espera,
    ROUND(
        (COUNT(CASE WHEN i.status = 'CONFIRMADA' THEN 1 END) / a.vagas_totais) * 100,
        2
    ) AS ocupacao_pct
FROM atividade a
JOIN inscricao i
  ON i.id_atividade = a.id_atividade
GROUP BY a.id_atividade, a.titulo, a.vagas_totais
HAVING (COUNT(CASE WHEN i.status = 'CONFIRMADA' THEN 1 END) / a.vagas_totais) * 100 >= 50
ORDER BY ocupacao_pct DESC, fila_espera DESC;

-- CONSULTA 2 (Subconsulta escalar sobre agregação)
-- Participantes confirmados cuja frequência em uma atividade está acima da
-- média geral de frequência de todas as inscrições com chamada realizada.
PROMPT [Consulta 2] Participantes acima da média geral de frequência (Subconsulta)
SELECT
    vf.nome_participante,
    vf.titulo_atividade,
    vf.total_presencas,
    vf.total_sessoes,
    vf.percentual_presenca
FROM vw_frequencia_participantes vf
WHERE vf.status_inscricao = 'CONFIRMADA'
  AND vf.total_sessoes > 0
  AND vf.percentual_presenca > (
      SELECT AVG(v2.percentual_presenca)
        FROM vw_frequencia_participantes v2
       WHERE v2.status_inscricao = 'CONFIRMADA'
         AND v2.total_sessoes > 0
  )
ORDER BY vf.percentual_presenca DESC, vf.nome_participante;

-- CONSULTA 3 (LEFT OUTER JOIN em cadeia)
-- Todos os palestrantes e suas atividades, incluindo palestrantes sem atividade
-- e atividades com zero inscritos ou zero certificados emitidos.
PROMPT [Consulta 3] Palestrantes, atividades, inscritos e certificados (LEFT OUTER JOIN)
SELECT
    pl.nome                                                   AS palestrante,
    NVL(a.titulo, '(Sem atividade cadastrada)')               AS atividade,
    COUNT(DISTINCT CASE WHEN i.status = 'CONFIRMADA' THEN i.id_inscricao END)
                                                              AS confirmados,
    COUNT(DISTINCT c.id_certificado)                          AS certificados_emitidos
FROM palestrante pl
LEFT OUTER JOIN atividade a
  ON a.id_palestrante = pl.id_palestrante
LEFT OUTER JOIN inscricao i
  ON i.id_atividade = a.id_atividade
LEFT OUTER JOIN certificado c
  ON c.id_inscricao = i.id_inscricao
GROUP BY pl.nome, a.titulo
ORDER BY pl.nome, a.titulo;

-- CONSULTA 4 (Operador de conjunto MINUS)
-- Participantes com inscrição confirmada que AINDA NÃO receberam nenhum
-- certificado emitido.
PROMPT [Consulta 4] Participantes confirmados ainda sem certificado (MINUS)
SELECT pt.id_participante, pt.nome, pt.email
  FROM participante pt
  JOIN inscricao i
    ON i.id_participante = pt.id_participante
 WHERE i.status = 'CONFIRMADA'
MINUS
SELECT pt.id_participante, pt.nome, pt.email
  FROM participante pt
  JOIN inscricao i
    ON i.id_participante = pt.id_participante
  JOIN certificado c
    ON c.id_inscricao = i.id_inscricao
ORDER BY 2;

-- CONSULTA 5 (Operador de conjunto UNION)
-- Diretório unificado de comunicação do evento reunindo Palestrantes e
-- Participantes ativos com seus respectivos papéis e origem.
PROMPT [Consulta 5] Diretório unificado de Palestrantes e Participantes ativos (UNION)
SELECT
    'PALESTRANTE'  AS papel,
    pl.nome,
    pl.email,
    pl.instituicao AS origem
FROM palestrante pl
UNION
SELECT
    'PARTICIPANTE (' || pt.tipo_vinculo || ')' AS papel,
    pt.nome,
    pt.email,
    NVL(pt.curso_ou_origem, 'Campus')          AS origem
FROM participante pt
WHERE pt.ativo = 'S'
ORDER BY 1, 2;

-- CONSULTA 6 (JOIN + Agregação + Subconsulta correlacionada com EXISTS)
-- Resumo por tipo de vínculo do participante comparando total de cadastrados,
-- inscrições confirmadas e quantos já obtiveram ao menos um certificado.
PROMPT [Consulta 6] Consolidado por tipo de vínculo com EXISTS (JOIN + Subconsulta)
SELECT
    pt.tipo_vinculo,
    COUNT(DISTINCT pt.id_participante) AS total_participantes,
    COUNT(CASE WHEN i.status = 'CONFIRMADA' THEN 1 END) AS inscricoes_confirmadas,
    COUNT(DISTINCT CASE
        WHEN EXISTS (
            SELECT 1
              FROM inscricao i2
              JOIN certificado c2
                ON c2.id_inscricao = i2.id_inscricao
             WHERE i2.id_participante = pt.id_participante
        ) THEN pt.id_participante
    END) AS participantes_certificados
FROM participante pt
LEFT OUTER JOIN inscricao i
  ON i.id_participante = pt.id_participante
GROUP BY pt.tipo_vinculo
ORDER BY inscricoes_confirmadas DESC, pt.tipo_vinculo;

PROMPT [OK] 03_views_consultas.sql executado com sucesso.
