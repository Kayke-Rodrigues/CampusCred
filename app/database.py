"""Gerenciamento de pool de conexões Oracle via python-oracledb (modo thin)."""

from contextlib import contextmanager
import os
import re
from typing import Iterator, Optional, Tuple

from dotenv import load_dotenv
import oracledb

load_dotenv()

_pool: Optional[oracledb.ConnectionPool] = None


def init_pool() -> oracledb.ConnectionPool:
    """Inicializa o pool de conexões Oracle em modo thin (sem precisar de Instant Client)."""
    global _pool
    if _pool is not None:
        return _pool

    dsn = os.getenv("ORACLE_DSN", "localhost:1521/XEPDB1")
    user = os.getenv("ORACLE_USER", "CAMPUSCRED")
    password = os.getenv("ORACLE_PASSWORD")

    if not password:
        raise RuntimeError(
            "Variável ORACLE_PASSWORD não configurada. Copie .env.example para .env e defina a senha."
        )

    _pool = oracledb.create_pool(
        user=user,
        password=password,
        dsn=dsn,
        min=1,
        max=6,
        increment=1,
        getmode=oracledb.POOL_GETMODE_WAIT,
        wait_timeout=5000,
        ping_interval=60,
        tcp_connect_timeout=15,
    )
    return _pool


def close_pool() -> None:
    """Fecha o pool de conexões ao encerrar a aplicação."""
    global _pool
    if _pool is not None:
        _pool.close()
        _pool = None


@contextmanager
def get_connection() -> Iterator[oracledb.Connection]:
    """Fornece uma conexão do pool garantindo rollback em falhas e liberação automática."""
    pool = init_pool()
    conn = pool.acquire()
    try:
        yield conn
    except Exception:
        try:
            conn.rollback()
        except Exception:
            pass
        raise
    finally:
        pool.release(conn)


def parse_oracle_error(exc: oracledb.DatabaseError) -> Tuple[int, str, str]:
    """Extrai código numérico, primeira linha ORA-XXXXX e mensagem limpa de um erro Oracle."""
    err_obj = exc.args[0] if exc.args else exc
    code = getattr(err_obj, "code", 0) or 0
    full_msg = getattr(err_obj, "message", str(exc)).strip()
    first_line = full_msg.splitlines()[0].strip() if full_msg else str(exc)

    # Remove prefixo ORA-20xxx: para exibição amigável mantendo o código real separado
    clean_msg = re.sub(r"^ORA-\d+:\s*", "", first_line).strip()
    return code, first_line, clean_msg
