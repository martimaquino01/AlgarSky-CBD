# Ligação à base de dados Oracle.
# O frontend não valida nada: chama os procedimentos da camada 2 e mostra as
# mensagens de erro que a base de dados devolve (RAISE_APPLICATION_ERROR).
import os
from contextlib import contextmanager

import oracledb

UTILIZADOR = os.environ.get('ALGARSKY_USER', 'BSCBD')
PASSWORD = os.environ.get('ALGARSKY_PASSWORD', 'deloitte')   # palavra-passe do BSCBD no tutorial das aulas
DSN = os.environ.get('ALGARSKY_DSN', 'localhost:1521/FREEPDB1')


class ErroBD(Exception):
    """Erro devolvido pela base de dados, já com a mensagem pronta a mostrar."""


def _mensagem(erro):
    # "ORA-20010: Email ja registado: x\nORA-06512: at ..." -> "Email ja registado: x"
    texto = str(erro).split('\n')[0]
    if texto.startswith('ORA-20'):
        texto = texto.split(': ', 1)[1]
    return texto


@contextmanager
def transacao():
    """Uma ação do utilizador = uma transação. Os procedimentos não fazem COMMIT:
    se tudo correr bem faz-se COMMIT aqui; se algum falhar, ROLLBACK."""
    con = None
    try:
        con = oracledb.connect(user=UTILIZADOR, password=PASSWORD, dsn=DSN, tcp_connect_timeout=3)
        yield con.cursor()
        con.commit()
    except oracledb.Error as e:
        if con:
            con.rollback()
        raise ErroBD(_mensagem(e)) from None
    finally:
        if con:
            con.close()


def chamar(cur, procedimento, *parametros, devolve_id=False, **nomeados):
    """Chama um procedimento. Com devolve_id=True acrescenta o parâmetro OUT
    (o id criado) no fim e devolve o seu valor."""
    parametros = list(parametros)
    if devolve_id:
        novo_id = cur.var(int)
        parametros.append(novo_id)
    cur.callproc(procedimento, parametros, keyword_parameters=nomeados or None)
    return novo_id.getvalue() if devolve_id else None


def ligada():
    """True se a base de dados responder (mostrado no login e no menu)."""
    try:
        with transacao() as cur:
            cur.execute('SELECT 1 FROM DUAL')
        return True
    except ErroBD:
        return False


def consultar(sql, **parametros):
    """Executa um SELECT e devolve uma lista de dicionários (nomes das colunas em minúsculas)."""
    with transacao() as cur:
        cur.execute(sql, parametros)
        colunas = [c[0].lower() for c in cur.description]
        return [dict(zip(colunas, linha)) for linha in cur.fetchall()]
