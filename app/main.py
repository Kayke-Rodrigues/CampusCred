"""CampusCred — API FastAPI integrada ao Oracle Database (Esquema CAMPUSCRED / PKG_CAMPUSCRED)."""

from contextlib import asynccontextmanager
import logging
from pathlib import Path
import re
from typing import Any, Dict, List, Optional

from fastapi import FastAPI, HTTPException, Path as ApiPath, Query, Request
from fastapi.responses import FileResponse, JSONResponse
from fastapi.staticfiles import StaticFiles
import oracledb
from pydantic import BaseModel, Field

from app.database import close_pool, get_connection, init_pool, parse_oracle_error

logger = logging.getLogger("campuscred")
STATIC_DIR = Path(__file__).resolve().parent / "static"
CPF_REGEX = re.compile(r"^\d{11}$")


@asynccontextmanager
async def lifespan(_app: FastAPI):
    init_pool()
    try:
        yield
    finally:
        close_pool()


app = FastAPI(
    title="CampusCred API",
    description="CampusCred — Gestão de Eventos, Inscrições, Presença e Certificados do Campus (Oracle PL/SQL + FastAPI)",
    version="1.0.0",
    lifespan=lifespan,
)


# Middleware de Cabeçalhos de Segurança HTTP + Anti-Cache para Frontend
@app.middleware("http")
async def add_security_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "DENY"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Permissions-Policy"] = "geolocation=(), microphone=(), camera=()"

    # Evita cache antigo de HTML/CSS/JS no navegador durante desenvolvimento e apresentação
    if request.url.path == "/" or request.url.path.startswith("/static/"):
        response.headers["Cache-Control"] = "no-store, no-cache, must-revalidate, max-age=0"
        response.headers["Pragma"] = "no-cache"

    # CSP estrita (script-src 'self', zero unsafe-inline em scripts) na aplicação
    if not request.url.path.startswith(("/docs", "/redoc", "/openapi.json")):
        response.headers["Content-Security-Policy"] = (
            "default-src 'self'; "
            "script-src 'self'; "
            "style-src 'self' 'unsafe-inline' https://fonts.googleapis.com; "
            "font-src 'self' https://fonts.gstatic.com; "
            "img-src 'self' data:; "
            "connect-src 'self'; "
            "frame-ancestors 'none'; "
            "base-uri 'self'"
        )
    return response


@app.exception_handler(oracledb.Error)
async def global_oracle_exception_handler(_request: Request, exc: oracledb.Error):
    if isinstance(exc, oracledb.DatabaseError):
        return _oracle_http_error(exc)
    logger.exception("Erro inesperado de driver Oracle: %s", exc)
    return JSONResponse(
        status_code=503,
        content={
            "ok": False,
            "oracle_code": None,
            "oracle_error": None,
            "message": "Serviço de banco de dados temporariamente indisponível.",
        },
    )


app.mount("/static", StaticFiles(directory=str(STATIC_DIR)), name="static")


# Schemas Pydantic
class InscricaoRequest(BaseModel):
    id_atividade: int = Field(..., ge=1, description="ID da atividade desejada")
    id_participante: int = Field(..., ge=1, description="ID do participante")


class PresencaRequest(BaseModel):
    id_sessao: int = Field(..., ge=1)
    id_inscricao: int = Field(..., ge=1)
    presente: str = Field(..., pattern="^[SN]$")


# Helpers
def _mask_documento(valor: Optional[str]) -> Optional[str]:
    """Mascara CPFs (11 dígitos) em conformidade com a LGPD, preservando prontuários acadêmicos."""
    if not valor:
        return valor
    limpo = valor.strip()
    if CPF_REGEX.match(limpo):
        return f"***.{limpo[3:6]}.{limpo[6:9]}-**"
    return limpo


def _rows_to_dicts(cursor: oracledb.Cursor, mask_pii: bool = False) -> List[Dict[str, Any]]:
    cols = [col[0].lower() for col in cursor.description]
    result: List[Dict[str, Any]] = []
    for row in cursor.fetchall():
        item: Dict[str, Any] = {}
        for col, val in zip(cols, row):
            if hasattr(val, "isoformat"):
                item[col] = val.isoformat(sep=" ", timespec="seconds")
            elif mask_pii and col == "prontuario_cpf":
                item[col] = _mask_documento(val)
            else:
                item[col] = val
        result.append(item)
    return result


def _oracle_http_error(exc: oracledb.DatabaseError) -> JSONResponse:
    code, raw_line, clean_msg = parse_oracle_error(exc)

    # Apenas exceções de negócio controladas (-20001..-20999) são detalhadas ao cliente
    if 20000 <= code <= 20999:
        status_code = 409 if code in (20003, 20004) else 400
        return JSONResponse(
            status_code=status_code,
            content={
                "ok": False,
                "oracle_code": code,
                "oracle_error": raw_line,
                "message": clean_msg,
            },
        )

    # Erros internos de infraestrutura/SQL não vazam detalhes do banco ao cliente
    logger.exception("Erro interno Oracle (ORA-%05d): %s", code, raw_line)
    return JSONResponse(
        status_code=500,
        content={
            "ok": False,
            "oracle_code": None,
            "oracle_error": None,
            "message": "Erro interno ao processar a operação no banco de dados.",
        },
    )


# Frontend raiz
@app.get("/", include_in_schema=False)
def serve_index():
    return FileResponse(STATIC_DIR / "index.html")


# Saúde & KPIs do Dashboard
@app.get("/api/health")
def get_health():
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    USER AS db_user,
                    SYS_CONTEXT('USERENV', 'CON_NAME') AS pdb_name,
                    (SELECT COUNT(*) FROM atividade) AS total_atividades,
                    (SELECT COUNT(*) FROM inscricao WHERE status = 'CONFIRMADA') AS total_confirmadas,
                    (SELECT COUNT(*) FROM inscricao WHERE status = 'LISTA_ESPERA') AS total_fila,
                    (SELECT COUNT(*) FROM certificado) AS total_certificados,
                    (SELECT COUNT(*) FROM auditoria_inscricao) AS total_auditorias,
                    (SELECT COUNT(*) FROM log_erro) AS total_logs_erro
                FROM dual
                """
            )
            data = _rows_to_dicts(cur)[0]
    return {"ok": True, **data}


# Catálogo de Atividades & Participantes
@app.get("/api/atividades")
def listar_atividades():
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    id_evento,
                    nome_evento,
                    id_atividade,
                    titulo_atividade,
                    tipo_atividade,
                    local_sala,
                    data_hora_inicio,
                    data_hora_fim,
                    carga_horaria,
                    status_atividade,
                    nome_palestrante,
                    vagas_totais,
                    qtd_confirmados,
                    qtd_lista_espera,
                    vagas_disponiveis,
                    taxa_ocupacao_pct,
                    (SELECT COUNT(*) FROM sessao_chamada sc WHERE sc.id_atividade = vw.id_atividade) AS qtd_sessoes
                FROM vw_atividades_lotacao vw
                ORDER BY data_hora_inicio, id_atividade
                """
            )
            return {"ok": True, "atividades": _rows_to_dicts(cur)}


@app.get("/api/participantes")
def listar_participantes():
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    id_participante,
                    nome,
                    email,
                    prontuario_cpf,
                    tipo_vinculo,
                    curso_ou_origem,
                    ativo
                FROM participante
                ORDER BY id_participante
                """
            )
            return {"ok": True, "participantes": _rows_to_dicts(cur, mask_pii=True)}


# Inscrições (PKG_CAMPUSCRED.prc_inscrever_participante / prc_cancelar_inscricao)
@app.get("/api/inscricoes")
def listar_inscricoes(id_atividade: Optional[int] = Query(default=None, ge=1)):
    with get_connection() as conn:
        with conn.cursor() as cur:
            sql = """
                SELECT
                    i.id_inscricao,
                    i.id_atividade,
                    a.titulo AS titulo_atividade,
                    a.data_hora_inicio,
                    a.data_hora_fim,
                    i.id_participante,
                    pt.nome AS nome_participante,
                    pt.prontuario_cpf,
                    pt.tipo_vinculo,
                    i.status,
                    i.posicao_fila,
                    i.data_inscricao,
                    i.data_atualizacao,
                    pkg_campuscred.fnc_calcular_percentual_presenca(i.id_inscricao) AS percentual_presenca,
                    (SELECT c.codigo_validacao FROM certificado c WHERE c.id_inscricao = i.id_inscricao) AS codigo_certificado
                FROM inscricao i
                JOIN atividade a
                  ON a.id_atividade = i.id_atividade
                JOIN participante pt
                  ON pt.id_participante = i.id_participante
            """
            params: Dict[str, Any] = {}
            if id_atividade is not None:
                sql += " WHERE i.id_atividade = :id_atividade"
                params["id_atividade"] = id_atividade

            sql += """
                ORDER BY
                    i.id_atividade,
                    CASE i.status WHEN 'CONFIRMADA' THEN 1 WHEN 'LISTA_ESPERA' THEN 2 ELSE 3 END,
                    NVL(i.posicao_fila, 9999),
                    i.id_inscricao
            """
            cur.execute(sql, params)
            return {"ok": True, "inscricoes": _rows_to_dicts(cur, mask_pii=True)}


@app.post("/api/inscricoes")
def inscrever_participante(payload: InscricaoRequest):
    try:
        with get_connection() as conn:
            with conn.cursor() as cur:
                out_id = cur.var(oracledb.NUMBER)
                out_status = cur.var(oracledb.STRING, 30)
                out_pos = cur.var(oracledb.NUMBER)

                cur.callproc(
                    "pkg_campuscred.prc_inscrever_participante",
                    [
                        payload.id_atividade,
                        payload.id_participante,
                        out_id,
                        out_status,
                        out_pos,
                    ],
                )

                id_insc = int(out_id.getvalue())
                status = out_status.getvalue()
                pos = int(out_pos.getvalue()) if out_pos.getvalue() is not None else None

                if status == "CONFIRMADA":
                    msg = f"Inscrição #{id_insc} confirmada com sucesso!"
                else:
                    msg = f"Atividade lotada! Inscrição #{id_insc} adicionada à LISTA DE ESPERA (posição {pos})."

                return {
                    "ok": True,
                    "id_inscricao": id_insc,
                    "status": status,
                    "posicao_fila": pos,
                    "message": msg,
                }
    except oracledb.DatabaseError as exc:
        return _oracle_http_error(exc)


@app.post("/api/inscricoes/{id_inscricao}/cancelar")
def cancelar_inscricao(id_inscricao: int = ApiPath(..., ge=1)):
    try:
        with get_connection() as conn:
            with conn.cursor() as cur:
                out_promovido = cur.var(oracledb.NUMBER)
                out_msg = cur.var(oracledb.STRING, 500)

                cur.callproc(
                    "pkg_campuscred.prc_cancelar_inscricao",
                    [id_inscricao, out_promovido, out_msg],
                )

                promovido = int(out_promovido.getvalue()) if out_promovido.getvalue() is not None else None
                nome_promovido = None
                if promovido is not None:
                    cur.execute(
                        """
                        SELECT pt.nome
                          FROM inscricao i
                          JOIN participante pt ON pt.id_participante = i.id_participante
                         WHERE i.id_inscricao = :id_insc
                        """,
                        {"id_insc": promovido},
                    )
                    row = cur.fetchone()
                    if row:
                        nome_promovido = row[0]

                return {
                    "ok": True,
                    "id_inscricao_cancelada": id_inscricao,
                    "id_inscricao_promovida": promovido,
                    "nome_promovido": nome_promovido,
                    "message": out_msg.getvalue(),
                }
    except oracledb.DatabaseError as exc:
        return _oracle_http_error(exc)


# Chamada / Frequência & Emissão/Validação de Certificados
@app.get("/api/atividades/{id_atividade}/chamada")
def obter_chamada_atividade(id_atividade: int = ApiPath(..., ge=1)):
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT id_atividade, titulo, status, carga_horaria, percentual_min_cert
                  FROM atividade
                 WHERE id_atividade = :id_ativ
                """,
                {"id_ativ": id_atividade},
            )
            ativs = _rows_to_dicts(cur)
            if not ativs:
                raise HTTPException(status_code=404, detail="Atividade não encontrada.")

            cur.execute(
                """
                SELECT id_sessao, numero_sessao, titulo_sessao, data_hora_sessao
                  FROM sessao_chamada
                 WHERE id_atividade = :id_ativ
                 ORDER BY numero_sessao
                """,
                {"id_ativ": id_atividade},
            )
            sessoes = _rows_to_dicts(cur)

            cur.execute(
                """
                SELECT
                    i.id_inscricao,
                    pt.id_participante,
                    pt.nome AS nome_participante,
                    pt.prontuario_cpf,
                    pkg_campuscred.fnc_calcular_percentual_presenca(i.id_inscricao) AS percentual_presenca,
                    (SELECT c.codigo_validacao FROM certificado c WHERE c.id_inscricao = i.id_inscricao) AS codigo_certificado
                FROM inscricao i
                JOIN participante pt ON pt.id_participante = i.id_participante
                WHERE i.id_atividade = :id_ativ
                  AND i.status = 'CONFIRMADA'
                ORDER BY pt.nome
                """,
                {"id_ativ": id_atividade},
            )
            confirmados = _rows_to_dicts(cur, mask_pii=True)

            cur.execute(
                """
                SELECT p.id_sessao, p.id_inscricao, p.presente
                  FROM presenca p
                  JOIN sessao_chamada sc ON sc.id_sessao = p.id_sessao
                 WHERE sc.id_atividade = :id_ativ
                """,
                {"id_ativ": id_atividade},
            )
            mapa_presencas = {f"{r[0]}:{r[1]}": r[2] for r in cur.fetchall()}

            return {
                "ok": True,
                "atividade": ativs[0],
                "sessoes": sessoes,
                "confirmados": confirmados,
                "presencas": mapa_presencas,
            }


@app.post("/api/presencas")
def registrar_presenca(payload: PresencaRequest):
    try:
        with get_connection() as conn:
            with conn.cursor() as cur:
                # Valida integridade cruzada: sessão e inscrição devem pertencer à mesma atividade
                # e a inscrição precisa estar CONFIRMADA (impede falsificação de presença entre atividades)
                cur.execute(
                    """
                    SELECT sc.id_atividade, i.id_atividade, i.status
                      FROM sessao_chamada sc
                      JOIN inscricao i
                        ON i.id_inscricao = :id_inscricao
                     WHERE sc.id_sessao = :id_sessao
                    """,
                    {
                        "id_sessao": payload.id_sessao,
                        "id_inscricao": payload.id_inscricao,
                    },
                )
                row = cur.fetchone()
                if not row:
                    return JSONResponse(
                        status_code=404,
                        content={"ok": False, "message": "Sessão de chamada ou inscrição não encontrada."},
                    )

                ativ_sessao, ativ_insc, status_insc = row
                if ativ_sessao != ativ_insc:
                    return JSONResponse(
                        status_code=400,
                        content={
                            "ok": False,
                            "message": "A sessão de chamada informada não pertence à mesma atividade da inscrição.",
                        },
                    )
                if status_insc != "CONFIRMADA":
                    return JSONResponse(
                        status_code=400,
                        content={
                            "ok": False,
                            "message": f"Só é permitido registrar presença para inscrições CONFIRMADAS (status atual: {status_insc}).",
                        },
                    )

                cur.execute(
                    """
                    MERGE INTO presenca dst
                    USING (
                        SELECT :id_sessao AS id_sessao,
                               :id_inscricao AS id_inscricao,
                               :presente AS presente
                          FROM dual
                    ) src
                       ON (dst.id_sessao = src.id_sessao AND dst.id_inscricao = src.id_inscricao)
                    WHEN MATCHED THEN
                        UPDATE SET dst.presente = src.presente, dst.registrado_em = SYSTIMESTAMP
                    WHEN NOT MATCHED THEN
                        INSERT (id_sessao, id_inscricao, presente, registrado_em)
                        VALUES (src.id_sessao, src.id_inscricao, src.presente, SYSTIMESTAMP)
                    """,
                    {
                        "id_sessao": payload.id_sessao,
                        "id_inscricao": payload.id_inscricao,
                        "presente": payload.presente,
                    },
                )
                conn.commit()

                novo_perc = cur.callfunc(
                    "pkg_campuscred.fnc_calcular_percentual_presenca",
                    oracledb.NUMBER,
                    [payload.id_inscricao],
                )
                return {
                    "ok": True,
                    "id_sessao": payload.id_sessao,
                    "id_inscricao": payload.id_inscricao,
                    "presente": payload.presente,
                    "percentual_presenca": float(novo_perc or 0),
                }
    except oracledb.DatabaseError as exc:
        return _oracle_http_error(exc)


@app.post("/api/atividades/{id_atividade}/certificados")
def emitir_certificados(id_atividade: int = ApiPath(..., ge=1)):
    try:
        with get_connection() as conn:
            with conn.cursor() as cur:
                out_emitidos = cur.var(oracledb.NUMBER)
                out_ignorados = cur.var(oracledb.NUMBER)

                cur.callproc(
                    "pkg_campuscred.prc_emitir_certificados_atividade",
                    [id_atividade, out_emitidos, out_ignorados],
                )

                emitidos = int(out_emitidos.getvalue() or 0)
                ignorados = int(out_ignorados.getvalue() or 0)
                return {
                    "ok": True,
                    "id_atividade": id_atividade,
                    "qtd_emitidos": emitidos,
                    "qtd_ignorados": ignorados,
                    "message": (
                        f"Processamento concluído: {emitidos} certificado(s) emitido(s) "
                        f"e {ignorados} inscrição(ões) abaixo de 75% ignorada(s)."
                    ),
                }
    except oracledb.DatabaseError as exc:
        return _oracle_http_error(exc)


@app.get("/api/certificados")
def listar_certificados():
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    id_certificado,
                    codigo_validacao,
                    emitido_em,
                    percentual_presenca,
                    carga_horaria,
                    nome_participante,
                    prontuario_cpf,
                    nome_evento,
                    id_atividade,
                    titulo_atividade,
                    nome_palestrante
                FROM vw_certificados_emitidos
                ORDER BY emitido_em DESC, id_certificado DESC
                """
            )
            return {"ok": True, "certificados": _rows_to_dicts(cur, mask_pii=True)}


@app.get("/api/certificados/validar/{codigo}")
def validar_certificado(
    codigo: str = ApiPath(..., min_length=4, max_length=40, pattern=r"^[A-Za-z0-9\-]+$")
):
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    id_certificado,
                    codigo_validacao,
                    emitido_em,
                    percentual_presenca,
                    carga_horaria,
                    nome_participante,
                    prontuario_cpf,
                    nome_evento,
                    titulo_atividade,
                    nome_palestrante
                FROM vw_certificados_emitidos
                WHERE UPPER(codigo_validacao) = UPPER(:codigo)
                """,
                {"codigo": codigo.strip()},
            )
            rows = _rows_to_dicts(cur, mask_pii=True)
            if not rows:
                return JSONResponse(
                    status_code=404,
                    content={
                        "ok": False,
                        "valido": False,
                        "message": "Nenhum certificado encontrado para o código informado.",
                    },
                )
            return {"ok": True, "valido": True, "certificado": rows[0]}


# Painel ao Vivo: AUDITORIA_INSCRICAO e LOG_ERRO
@app.get("/api/auditoria")
def listar_auditoria():
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    au.id_auditoria,
                    au.id_inscricao,
                    pt.nome AS nome_participante,
                    a.titulo AS titulo_atividade,
                    au.operacao,
                    au.status_anterior,
                    au.status_novo,
                    au.usuario_bd,
                    au.registrado_em,
                    au.observacao
                FROM auditoria_inscricao au
                JOIN inscricao i ON i.id_inscricao = au.id_inscricao
                JOIN participante pt ON pt.id_participante = i.id_participante
                JOIN atividade a ON a.id_atividade = i.id_atividade
                ORDER BY au.id_auditoria DESC
                FETCH FIRST 50 ROWS ONLY
                """
            )
            return {"ok": True, "auditorias": _rows_to_dicts(cur)}


@app.get("/api/logs-erro")
def listar_logs_erro():
    with get_connection() as conn:
        with conn.cursor() as cur:
            cur.execute(
                """
                SELECT
                    id_log,
                    origem,
                    codigo_erro,
                    mensagem_erro,
                    contexto,
                    usuario_bd,
                    ocorrido_em
                FROM log_erro
                ORDER BY id_log DESC
                FETCH FIRST 50 ROWS ONLY
                """
            )
            return {"ok": True, "logs": _rows_to_dicts(cur)}
