"""Script rápido para validar a conexão Python (python-oracledb thin mode) com o Oracle."""

import os
import sys
from dotenv import load_dotenv
import oracledb


def main() -> int:
    load_dotenv()

    dsn = os.getenv("ORACLE_DSN", "localhost:1521/XEPDB1")
    user = os.getenv("ORACLE_USER", "CAMPUSCRED")
    password = os.getenv("ORACLE_PASSWORD")

    if not password:
        print("[ERRO] Defina ORACLE_PASSWORD no arquivo .env antes de testar.")
        return 1

    try:
        with oracledb.connect(user=user, password=password, dsn=dsn) as conn:
            with conn.cursor() as cur:
                cur.execute("SELECT USER, SYS_CONTEXT('USERENV', 'CON_NAME') FROM dual")
                db_user, pdb_name = cur.fetchone()

                cur.execute("SELECT COUNT(*) FROM vw_atividades_lotacao")
                qtd_atividades = cur.fetchone()[0]

                cur.execute("SELECT COUNT(*) FROM vw_certificados_emitidos")
                qtd_certificados = cur.fetchone()[0]

                print(f"[OK] Conectado via python-oracledb (thin mode) em {dsn}")
                print(f"     Usuário: {db_user} | Container: {pdb_name}")
                print(f"     Atividades na view: {qtd_atividades} | Certificados emitidos: {qtd_certificados}")
        return 0
    except oracledb.Error as exc:
        print(f"[ERRO] Falha ao conectar em {dsn}: {exc}")
        return 2


if __name__ == "__main__":
    sys.exit(main())
