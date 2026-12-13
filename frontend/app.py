# AlgarSky - frontend em Flask.
# Regra: o frontend NÃO valida regras de negócio. Cada formulário chama um
# procedimento da camada 2 (scripts 09 a 12); se a base de dados recusar, a
# mensagem do RAISE_APPLICATION_ERROR é mostrada ao utilizador.
# As consultas (SELECT) só servem para mostrar dados nas páginas.
import os
from datetime import datetime
from functools import wraps

from flask import Flask, flash, redirect, render_template, request, session, url_for

from bd import ErroBD, chamar, consultar, ligada, transacao

app = Flask(__name__)
app.secret_key = os.environ.get('ALGARSKY_SECRET', 'algarsky-dev')

PERFIS = ['PASSAGEIRO', 'OPERADOR', 'ADMIN']
ESTADOS_VOO = ['ATRASADO', 'EM_CURSO', 'CONCLUIDO', 'CANCELADO']
METODOS = ['CARTAO_CREDITO', 'MBWAY', 'MULTIBANCO', 'TRANSFERENCIA', 'PAYPAL']


# ------------------------------------------------------------ auxiliares
def campo(nome):
    """Texto do formulário (None se vazio: a BD decide se é obrigatório)."""
    valor = request.form.get(nome, '').strip()
    return valor or None


def numero(nome):
    """Número escrito à portuguesa: aceita '178,50' e '1 478'."""
    valor = campo(nome)
    return float(valor.replace(' ', '').replace(',', '.')) if valor else None


def texto_para_data(valor):
    """'31/12/2026' ou '31/12/2026 16:00' (formato português, 24 h) -> datetime.
    Erro (ValueError) se não for uma data válida."""
    valor = (valor or '').strip()
    if not valor:
        return None
    return datetime.strptime(valor, '%d/%m/%Y %H:%M' if ' ' in valor else '%d/%m/%Y')


def data_hora(nome):
    """Campo de data ou data e hora do formulário (dd/mm/aaaa ou dd/mm/aaaa hh:mm)."""
    return texto_para_data(campo(nome))


def data_iso(valor):
    """Data dos filtros (dd/mm/aaaa) -> 'aaaa-mm-dd' para as consultas. None se vazia ou inválida."""
    try:
        data = texto_para_data(valor)
        return data.strftime('%Y-%m-%d') if data else None
    except ValueError:
        flash(f'Data inválida: {valor} (use dd/mm/aaaa).', 'erro')
        return None


def executar(mensagem_ok, acao):
    """Corre a ação numa transação e mostra o resultado (ou o erro da BD)."""
    try:
        with transacao() as cur:
            resultado = acao(cur)
        flash(mensagem_ok.format(resultado), 'ok')
        return resultado
    except ErroBD as e:
        flash(str(e), 'erro')
    except ValueError:
        # só acontece se o texto não puder ser convertido para NUMBER/DATE (parâmetros dos procedimentos)
        flash('Um dos campos não tem um número ou uma data válida (datas: dd/mm/aaaa hh:mm).', 'erro')
    return None


def utilizador():
    return session['id_utilizador']


def pode(permissao):
    """Só serve para mostrar ou esconder menus e formulários. Quem decide se a
    operação é permitida é a base de dados (SP_VALIDAR_PERMISSAO)."""
    return permissao in session.get('permissoes', [])


def ver_todos():
    # sem GERIR_OUTROS_PASSAGEIROS, as páginas só mostram os dados do próprio cliente
    return 1 if pode('GERIR_OUTROS_PASSAGEIROS') else 0


def login_obrigatorio(funcao):
    @wraps(funcao)
    def interna(*args, **kwargs):
        if 'id_utilizador' not in session:
            return redirect(url_for('login'))
        return funcao(*args, **kwargs)
    return interna


def so_com(permissao):
    """Páginas só de consulta para funcionários (voos, relatórios, utilizadores).
    Nas operações quem decide é a BD; aqui são SELECTs, por isso o frontend
    não os mostra a quem não tem a permissão."""
    def decorador(funcao):
        @wraps(funcao)
        def interna(*args, **kwargs):
            if not pode(permissao):
                flash('Esta página é só para funcionários.', 'erro')
                return redirect(url_for('reservar'))
            return funcao(*args, **kwargs)
        return interna
    return decorador


app.jinja_env.globals['pode'] = pode


@app.context_processor
def estado_da_ligacao():
    # todas as páginas sabem se a base de dados está ligada
    return {'bd_ligada': ligada()}


ROTULOS = {'EM_CURSO': 'Em curso', 'CONCLUIDO': 'Concluído', 'VALIDO': 'Válido',
           'CARTAO_CREDITO': 'Cartão de crédito', 'TRANSFERENCIA': 'Transferência',
           'MBWAY': 'MB WAY', 'PAYPAL': 'PayPal'}


@app.template_filter('rotulo')
def rotulo(valor):
    """'EM_CURSO' -> 'Em curso' (só para mostrar; a BD continua a receber os códigos)."""
    return ROTULOS.get(valor, str(valor).replace('_', ' ').capitalize())


@app.template_filter('dt')
def formatar_data(valor, formato='%d/%m/%Y %H:%M'):
    return valor.strftime(formato) if valor else '—'


@app.template_filter('pt')
def formatar_numero(valor, casas=0):
    """1478.0 -> '1 478' ; 94.4 com casas=1 -> '94,4' (separadores portugueses)."""
    texto = f'{valor or 0:,.{casas}f}'
    return texto.replace(',', ' ').replace('.', ',')


@app.template_filter('mes')
def formatar_mes(valor):
    """'2026-12' -> '12/2026'"""
    return f'{valor[5:7]}/{valor[:4]}' if valor else '—'


@app.template_filter('eur')
def formatar_euros(valor):
    texto = f'{valor or 0:,.2f}'.replace(',', ' ').replace('.', ',')
    return f'{texto} €'


# ------------------------------------------------------------ sessão
@app.route('/login', methods=['GET', 'POST'])
def login():
    if request.method == 'POST':
        try:
            with transacao() as cur:
                id_u = chamar(cur, 'SP_AUTENTICAR_UTILIZADOR', campo('email'), campo('password'),
                              devolve_id=True)
            dados = consultar('SELECT email FROM UTILIZADOR WHERE id_utilizador = :id_u', id_u=id_u)
            perfis = consultar('''
                SELECT p.nome FROM UTILIZADOR_PERFIL up JOIN PERFIL p ON p.id_perfil = up.id_perfil
                WHERE up.id_utilizador = :id_u''', id_u=id_u)
            permissoes = consultar('''
                SELECT DISTINCT pm.codigo
                FROM UTILIZADOR_PERFIL up
                JOIN PERFIL_PERMISSAO pp ON pp.id_perfil = up.id_perfil
                JOIN PERMISSAO pm        ON pm.id_permissao = pp.id_permissao
                WHERE up.id_utilizador = :id_u''', id_u=id_u)
            session.clear()
            session['id_utilizador'] = id_u
            session['email'] = dados[0]['email']
            session['perfis'] = [p['nome'] for p in perfis]
            session['permissoes'] = [p['codigo'] for p in permissoes]
            return redirect(url_for('reservar'))
        except ErroBD as e:
            flash(str(e), 'erro')
    return render_template('login.html')


@app.route('/registo', methods=['GET', 'POST'])
def registo():
    """Auto-registo de um cliente: cria a conta (perfil PASSAGEIRO) e o seu
    passageiro com o mesmo email, na mesma transação."""
    if request.method == 'POST':
        def acao(cur):
            id_u = chamar(cur, 'SP_REGISTAR_UTILIZADOR', campo('email'), campo('password'), 'PASSAGEIRO',
                          devolve_id=True)
            chamar(cur, 'SP_REGISTAR_PASSAGEIRO', id_u, campo('nome'), campo('email'), campo('documento'),
                   data_hora('data_nascimento'), devolve_id=True)
            return id_u
        if executar('Conta criada. Já pode entrar.', acao):
            return redirect(url_for('login'))
    return render_template('registo.html')


@app.route('/sair')
def sair():
    session.clear()
    return redirect(url_for('login'))


@app.route('/')
@login_obrigatorio
def inicio():
    return redirect(url_for('reservar'))


# ------------------------------------------------------------ voos e rotas
SQL_VOOS = '''
    SELECT v.id_voo, o.codigo AS origem, d.codigo AS destino, a.matricula,
           v.data_partida_prevista AS partida, v.data_chegada_prevista AS chegada,
           v.data_partida_real AS partida_real, v.data_chegada_real AS chegada_real,
           v.estado, FN_TAXA_OCUPACAO(v.id_voo) AS ocupacao
    FROM VOO v
    JOIN ROTA r      ON r.id_rota = v.id_rota
    JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
    JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
    JOIN AVIAO a     ON a.id_aviao = v.id_aviao
    WHERE v.data_partida_prevista >= TRUNC(SYSDATE) - :dias
      AND (:origem IS NULL OR o.codigo = :origem)
      AND (:destino IS NULL OR d.codigo = :destino)
    ORDER BY v.data_partida_prevista
    FETCH FIRST 100 ROWS ONLY'''


@app.route('/voos')
@login_obrigatorio
@so_com('GERIR_VOOS')
def voos():
    filtro = {'origem': request.args.get('origem') or None,
              'destino': request.args.get('destino') or None,
              'dias': int(request.args.get('dias') or 1)}
    try:
        lista = consultar(SQL_VOOS, **filtro)
        aeroportos = consultar('SELECT codigo, nome, cidade FROM AEROPORTO ORDER BY codigo')
        rotas, avioes, ativos = [], [], []
        if pode('GERIR_VOOS'):
            # voos que ainda podem mudar de estado (para escolher numa lista em vez de escrever o número)
            ativos = consultar('''
                SELECT v.id_voo, o.codigo AS origem, d.codigo AS destino, v.data_partida_prevista AS partida, v.estado
                FROM VOO v
                JOIN ROTA r      ON r.id_rota = v.id_rota
                JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
                JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
                WHERE v.estado IN ('AGENDADO', 'ATRASADO', 'EM_CURSO')
                  AND v.data_partida_prevista BETWEEN SYSDATE - 2 AND SYSDATE + 30
                ORDER BY v.data_partida_prevista''')
            rotas = consultar('''
                SELECT r.id_rota, o.codigo AS origem, d.codigo AS destino, r.distancia_km
                FROM ROTA r
                JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
                JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
                ORDER BY o.codigo, d.codigo''')
            avioes = consultar('''
                SELECT a.matricula, a.estado, t.designacao, t.capacidade_maxima
                FROM AVIAO a JOIN TIPO_AVIAO t ON t.id_tipo_aviao = a.id_tipo_aviao
                ORDER BY a.matricula''')
    except ErroBD as e:
        flash(str(e), 'erro')
        lista, aeroportos, rotas, avioes, ativos = [], [], [], [], []
    return render_template('voos.html', voos=lista, aeroportos=aeroportos, rotas=rotas, avioes=avioes, ativos=ativos,
                           filtro=filtro, estados=ESTADOS_VOO)


@app.post('/voos/rota')
@login_obrigatorio
def criar_rota():
    executar('Rota {} criada', lambda cur: chamar(
        cur, 'SP_CRIAR_ROTA', utilizador(), campo('origem'), campo('destino'), numero('distancia'),
        devolve_id=True))
    return redirect(url_for('voos'))


@app.post('/voos/agendar')
@login_obrigatorio
def agendar_voo():
    executar('Voo {} agendado', lambda cur: chamar(
        cur, 'SP_AGENDAR_VOO', utilizador(), numero('id_rota'), campo('matricula'),
        data_hora('partida'), data_hora('chegada'), devolve_id=True))
    return redirect(url_for('voos'))


@app.post('/voos/estado')
@login_obrigatorio
def alterar_estado_voo():
    def acao(cur):
        hora = data_hora('data_hora')
        # sem hora indicada, a BD usa o valor por omissão do parâmetro (SYSDATE)
        extra = [hora] if hora else []
        chamar(cur, 'SP_ALTERAR_ESTADO_VOO', utilizador(), numero('id_voo'), campo('estado'), *extra)
    executar('Estado do voo alterado', acao)
    return redirect(url_for('voos'))


# ------------------------------------------------------------ passageiros
@app.route('/passageiros', methods=['GET', 'POST'])
@login_obrigatorio
def passageiros():
    if request.method == 'POST':
        executar('Passageiro {} registado', lambda cur: chamar(
            cur, 'SP_REGISTAR_PASSAGEIRO', utilizador(), campo('nome'), campo('email'), campo('documento'),
            data_hora('data_nascimento'), devolve_id=True))
        return redirect(url_for('passageiros'))

    pesquisa = request.args.get('q') or None
    try:
        lista = consultar('''
            SELECT id_passageiro, nome, email, documento_identificacao AS documento, data_nascimento
            FROM PASSAGEIRO
            WHERE (:todos = 1 OR email = :email)
              AND (:q IS NULL OR LOWER(nome) LIKE '%' || LOWER(:q) || '%'
                              OR LOWER(email) LIKE '%' || LOWER(:q) || '%')
            ORDER BY id_passageiro DESC
            FETCH FIRST 50 ROWS ONLY''', todos=ver_todos(), email=session['email'], q=pesquisa)
    except ErroBD as e:
        flash(str(e), 'erro')
        lista = []
    return render_template('passageiros.html', passageiros=lista, pesquisa=pesquisa or '')


# ------------------------------------------------------------ reservas
# ------------------------------------------------------------ reservar voo (como num site de companhia aérea)
# 1) De / Para / Data  2) escolher o voo  3) escolher o lugar  4) pagar (página da reserva).
# As consultas só servem para mostrar opções; criar a reserva e emitir o bilhete
# continua a ser feito por SP_CRIAR_RESERVA e SP_EMITIR_BILHETE, que validam tudo.
@app.route('/reservar', methods=['GET', 'POST'])
@login_obrigatorio
def reservar():
    if request.method == 'POST':
        def acao(cur):
            id_reserva = chamar(cur, 'SP_CRIAR_RESERVA', utilizador(), numero('id_passageiro'), devolve_id=True)
            chamar(cur, 'SP_EMITIR_BILHETE', utilizador(), id_reserva, numero('id_voo'), campo('lugar'),
                   numero('preco'), devolve_id=True)
            return id_reserva
        # reserva e bilhete na mesma transação: se o bilhete falhar, a reserva também é desfeita
        id_reserva = executar('Reserva {} criada com o bilhete. Falta só o pagamento.', acao)
        if id_reserva:
            return redirect(url_for('reserva', id_reserva=id_reserva))
        return redirect(url_for('reservar', origem=campo('origem'), destino=campo('destino'), data=campo('data'),
                                id_passageiro=campo('id_passageiro'), voo=campo('id_voo')))

    p = {'origem': request.args.get('origem') or None, 'destino': request.args.get('destino') or None,
         'data': request.args.get('data') or datetime.now().strftime('%d/%m/%Y'),
         'id_passageiro': request.args.get('id_passageiro') or None,
         'voo': request.args.get('voo', type=int)}
    voos_encontrados, voo, mapa = [], None, []
    try:
        aeroportos = consultar('SELECT codigo, cidade FROM AEROPORTO ORDER BY cidade')
        # pares origem-destino que têm rota, para a lista "Para" só mostrar destinos possíveis
        rotas = consultar('''
            SELECT o.codigo AS origem, d.codigo AS destino
            FROM ROTA r
            JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
            JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino''')
        passageiros = consultar('''
            SELECT id_passageiro, nome, email FROM PASSAGEIRO
            WHERE (:todos = 1 OR email = :email)
            ORDER BY nome''', todos=ver_todos(), email=session['email'])
        if p['origem'] and p['destino']:
            voos_encontrados = consultar('''
                SELECT v.id_voo, v.data_partida_prevista AS partida, v.data_chegada_prevista AS chegada,
                       ROUND((v.data_chegada_prevista - v.data_partida_prevista) * 24 * 60) AS minutos,
                       a.matricula, t.designacao,
                       t.capacidade_maxima - (SELECT COUNT(*) FROM BILHETE b
                                               WHERE b.id_voo = v.id_voo AND b.estado <> 'CANCELADO') AS livres,
                       ROUND(30 + r.distancia_km * 0.10) AS preco
                FROM VOO v
                JOIN ROTA r       ON r.id_rota = v.id_rota
                JOIN AEROPORTO o  ON o.id_aeroporto = r.id_aeroporto_origem
                JOIN AEROPORTO d  ON d.id_aeroporto = r.id_aeroporto_destino
                JOIN AVIAO a      ON a.id_aviao = v.id_aviao
                JOIN TIPO_AVIAO t ON t.id_tipo_aviao = a.id_tipo_aviao
                WHERE o.codigo = :origem AND d.codigo = :destino
                  AND v.estado IN ('AGENDADO', 'ATRASADO')
                  AND v.data_partida_prevista >= GREATEST(SYSDATE, TO_DATE(:data, 'YYYY-MM-DD'))
                ORDER BY v.data_partida_prevista
                FETCH FIRST 8 ROWS ONLY''', origem=p['origem'], destino=p['destino'],
                data=data_iso(p['data']) or datetime.now().strftime('%Y-%m-%d'))
        if p['voo']:
            linha = consultar('''
                SELECT v.id_voo, o.codigo AS origem, o.cidade AS cidade_origem, d.codigo AS destino,
                       d.cidade AS cidade_destino, v.data_partida_prevista AS partida,
                       v.data_chegada_prevista AS chegada, t.capacidade_maxima AS capacidade, t.designacao,
                       ROUND(30 + r.distancia_km * 0.10) AS preco_sugerido
                FROM VOO v
                JOIN ROTA r       ON r.id_rota = v.id_rota
                JOIN AEROPORTO o  ON o.id_aeroporto = r.id_aeroporto_origem
                JOIN AEROPORTO d  ON d.id_aeroporto = r.id_aeroporto_destino
                JOIN AVIAO a      ON a.id_aviao = v.id_aviao
                JOIN TIPO_AVIAO t ON t.id_tipo_aviao = a.id_tipo_aviao
                WHERE v.id_voo = :id_voo''', id_voo=p['voo'])
            if linha:
                voo = linha[0]
                ocupados = {b['lugar'] for b in consultar(
                    "SELECT lugar FROM BILHETE WHERE id_voo = :id_voo AND estado <> 'CANCELADO'", id_voo=p['voo'])}
                mapa = mapa_lugares(voo['capacidade'], ocupados)
    except ErroBD as e:
        flash(str(e), 'erro')
        aeroportos, rotas, passageiros = [], [], []
    return render_template('reservar.html', p=p, aeroportos=aeroportos, rotas=rotas, passageiros=passageiros,
                           voos=voos_encontrados, voo=voo, mapa=mapa)


# As reservas novas são feitas em "Reservar voo" (escolher o voo e o lugar de uma vez).
@app.route('/reservas')
@login_obrigatorio
def reservas():
    filtro = request.args.get('id_passageiro') or None
    try:
        lista = consultar('''
            SELECT r.id_reserva, r.data_reserva, r.estado, p.id_passageiro, p.nome,
                   (SELECT LISTAGG(o.codigo || ' → ' || d.codigo || ' ' || TO_CHAR(v.data_partida_prevista, 'DD/MM HH24:MI'), ', ')
                           WITHIN GROUP (ORDER BY v.data_partida_prevista)
                      FROM BILHETE b
                      JOIN VOO v       ON v.id_voo = b.id_voo
                      JOIN ROTA ro     ON ro.id_rota = v.id_rota
                      JOIN AEROPORTO o ON o.id_aeroporto = ro.id_aeroporto_origem
                      JOIN AEROPORTO d ON d.id_aeroporto = ro.id_aeroporto_destino
                     WHERE b.id_reserva = r.id_reserva AND b.estado <> 'CANCELADO') AS voos,
                   (SELECT NVL(SUM(b.preco), 0) FROM BILHETE b
                     WHERE b.id_reserva = r.id_reserva AND b.estado <> 'CANCELADO') AS total
            FROM RESERVA r
            JOIN PASSAGEIRO p ON p.id_passageiro = r.id_passageiro
            WHERE (:todos = 1 OR p.email = :email)
              AND (:id_passageiro IS NULL OR p.id_passageiro = :id_passageiro)
            ORDER BY r.id_reserva DESC
            FETCH FIRST 50 ROWS ONLY''', todos=ver_todos(), email=session['email'], id_passageiro=filtro)
        # lista de passageiros para filtrar pelo nome (só quem atua sobre qualquer passageiro)
        todos = consultar('SELECT id_passageiro, nome, email FROM PASSAGEIRO ORDER BY nome') if ver_todos() else []
    except ErroBD as e:
        flash(str(e), 'erro')
        lista, todos = [], []
    return render_template('reservas.html', reservas=lista, passageiros=todos, filtro=filtro or '')


@app.route('/reservas/<int:id_reserva>')
@login_obrigatorio
def reserva(id_reserva):
    try:
        dados = consultar('''
            SELECT r.id_reserva, r.data_reserva, r.estado, p.id_passageiro, p.nome, p.email,
                   (SELECT NVL(SUM(preco), 0) FROM BILHETE
                     WHERE id_reserva = r.id_reserva AND estado <> 'CANCELADO') AS total,
                   (SELECT NVL(SUM(valor), 0) FROM PAGAMENTO
                     WHERE id_reserva = r.id_reserva AND estado = 'CONCLUIDO') AS pago
            FROM RESERVA r
            JOIN PASSAGEIRO p ON p.id_passageiro = r.id_passageiro
            WHERE r.id_reserva = :id_reserva
              AND (:todos = 1 OR p.email = :email)''',
                          id_reserva=id_reserva, todos=ver_todos(), email=session['email'])
        if not dados:
            flash(f'A reserva {id_reserva} não existe ou não lhe pertence.', 'erro')
            return redirect(url_for('reservas'))
        bilhetes = consultar('''
            SELECT b.id_bilhete, b.id_voo, o.codigo AS origem, d.codigo AS destino,
                   v.data_partida_prevista AS partida, b.lugar, b.preco, b.estado
            FROM BILHETE b
            JOIN VOO v       ON v.id_voo = b.id_voo
            JOIN ROTA r      ON r.id_rota = v.id_rota
            JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
            JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
            WHERE b.id_reserva = :id_reserva
            ORDER BY b.id_bilhete''', id_reserva=id_reserva)
        pagamentos = consultar('''
            SELECT id_pagamento, data_pagamento, valor, metodo, estado
            FROM PAGAMENTO WHERE id_reserva = :id_reserva ORDER BY id_pagamento''', id_reserva=id_reserva)
        # voos que ainda aceitam bilhetes (só para preencher a lista; a BD volta a verificar)
        voos_abertos = consultar('''
            SELECT o.id_voo, o.rota, o.partida, o.ocupacao_pct AS ocupacao,
                   o.capacidade - o.lugares_ocupados AS livres
            FROM V_OCUPACAO_VOOS o
            WHERE o.estado IN ('AGENDADO', 'ATRASADO') AND o.partida > SYSDATE
            ORDER BY o.partida
            FETCH FIRST 40 ROWS ONLY''')
        # voo escolhido: mapa de lugares (ocupados e livres) e preço sugerido
        voo, mapa = None, []
        id_voo = request.args.get('voo', type=int)
        if id_voo:
            linha = consultar('''
                SELECT v.id_voo, o.codigo AS origem, d.codigo AS destino, v.data_partida_prevista AS partida,
                       t.capacidade_maxima AS capacidade, t.designacao, r.distancia_km,
                       ROUND(30 + r.distancia_km * 0.10) AS preco_sugerido
                FROM VOO v
                JOIN ROTA r       ON r.id_rota = v.id_rota
                JOIN AEROPORTO o  ON o.id_aeroporto = r.id_aeroporto_origem
                JOIN AEROPORTO d  ON d.id_aeroporto = r.id_aeroporto_destino
                JOIN AVIAO a      ON a.id_aviao = v.id_aviao
                JOIN TIPO_AVIAO t ON t.id_tipo_aviao = a.id_tipo_aviao
                WHERE v.id_voo = :id_voo''', id_voo=id_voo)
            if linha:
                voo = linha[0]
                ocupados = {b['lugar'] for b in consultar(
                    "SELECT lugar FROM BILHETE WHERE id_voo = :id_voo AND estado <> 'CANCELADO'", id_voo=id_voo)}
                mapa = mapa_lugares(voo['capacidade'], ocupados)
    except ErroBD as e:
        flash(str(e), 'erro')
        return redirect(url_for('reservas'))
    return render_template('reserva.html', r=dados[0], bilhetes=bilhetes, pagamentos=pagamentos,
                           voos=voos_abertos, voo=voo, mapa=mapa, metodos=METODOS)


def mapa_lugares(capacidade, ocupados):
    """Filas do avião (1 até capacidade/6) com os lugares A a F e se estão ocupados.
    É só para mostrar; quem decide se o lugar pode ser vendido é SP_EMITIR_BILHETE."""
    filas = -(-int(capacidade) // 6)     # arredonda para cima
    return [[(f'{fila}{letra}', f'{fila}{letra}' in ocupados) for letra in 'ABCDEF']
            for fila in range(1, filas + 1)]


@app.post('/reservas/<int:id_reserva>/bilhete')
@login_obrigatorio
def emitir_bilhete(id_reserva):
    emitido = executar('Bilhete {} emitido', lambda cur: chamar(
        cur, 'SP_EMITIR_BILHETE', utilizador(), id_reserva, numero('id_voo'), campo('lugar'),
        numero('preco'), devolve_id=True))
    # se a BD recusar, fica no mesmo voo para escolher outro lugar
    return redirect(url_for('reserva', id_reserva=id_reserva, voo=None if emitido else campo('id_voo')))


@app.post('/reservas/<int:id_reserva>/pagamento')
@login_obrigatorio
def registar_pagamento(id_reserva):
    executar('Pagamento {} registado', lambda cur: chamar(
        cur, 'SP_REGISTAR_PAGAMENTO', utilizador(), id_reserva, numero('valor'), campo('metodo'),
        devolve_id=True))
    return redirect(url_for('reserva', id_reserva=id_reserva))


@app.post('/reservas/<int:id_reserva>/cancelar')
@login_obrigatorio
def cancelar_reserva(id_reserva):
    executar('Reserva cancelada', lambda cur: chamar(
        cur, 'SP_CANCELAR_RESERVA', utilizador(), id_reserva))
    return redirect(url_for('reserva', id_reserva=id_reserva))


# ------------------------------------------------------------ utilizadores (ADMIN)
@app.route('/utilizadores', methods=['GET', 'POST'])
@login_obrigatorio
@so_com('GERIR_UTILIZADORES')
def utilizadores():
    if request.method == 'POST':
        # quem cria a conta vai em p_id_criador: a BD só aceita ADMIN/OPERADOR
        # se esse utilizador tiver GERIR_UTILIZADORES
        executar('Utilizador {} criado', lambda cur: chamar(
            cur, 'SP_REGISTAR_UTILIZADOR', campo('email'), campo('password'), campo('perfil'),
            devolve_id=True, p_id_criador=utilizador()))
        return redirect(url_for('utilizadores'))
    try:
        lista = consultar('''
            SELECT u.id_utilizador, u.email, u.ativo,
                   LISTAGG(p.nome, ', ') WITHIN GROUP (ORDER BY p.nome) AS perfis
            FROM UTILIZADOR u
            LEFT JOIN UTILIZADOR_PERFIL up ON up.id_utilizador = u.id_utilizador
            LEFT JOIN PERFIL p             ON p.id_perfil = up.id_perfil
            GROUP BY u.id_utilizador, u.email, u.ativo
            ORDER BY u.id_utilizador''')
    except ErroBD as e:
        flash(str(e), 'erro')
        lista = []
    return render_template('utilizadores.html', utilizadores=lista, perfis=PERFIS)


# ------------------------------------------------------------ relatórios (RR01 a RR06, alertas e auditoria)
@app.route('/relatorios')
@login_obrigatorio
@so_com('GERIR_VOOS')
def relatorios():
    f = {'limiar': float(request.args.get('limiar') or 90),
         'email': request.args.get('email') or None,
         'tipo': request.args.get('tipo') or None,
         'de': request.args.get('de') or None,
         'ate': request.args.get('ate') or None}
    try:
        # Fase 3: a view V_OCUPACAO_VOOS calcula a ocupação de todos os voos numa só consulta
        ocupacao = consultar('''
            SELECT id_voo, rota, partida, estado, ocupacao_pct AS ocupacao
            FROM V_OCUPACAO_VOOS
            WHERE ocupacao_pct >= :limiar
            ORDER BY ocupacao_pct DESC, partida
            FETCH FIRST 30 ROWS ONLY''', limiar=f['limiar'])
        rotas = consultar('''
            SELECT o.codigo || '-' || d.codigo AS rota, COUNT(*) AS bilhetes
            FROM BILHETE b
            JOIN VOO v       ON v.id_voo = b.id_voo
            JOIN ROTA r      ON r.id_rota = v.id_rota
            JOIN AEROPORTO o ON o.id_aeroporto = r.id_aeroporto_origem
            JOIN AEROPORTO d ON d.id_aeroporto = r.id_aeroporto_destino
            WHERE b.estado <> 'CANCELADO'
            GROUP BY o.codigo, d.codigo
            ORDER BY bilhetes DESC
            FETCH FIRST 10 ROWS ONLY''')
        receitas = consultar('''
            SELECT TO_CHAR(data_pagamento, 'YYYY-MM') AS mes, COUNT(*) AS pagamentos, SUM(valor) AS receita
            FROM PAGAMENTO
            WHERE estado = 'CONCLUIDO'
            GROUP BY TO_CHAR(data_pagamento, 'YYYY-MM')
            ORDER BY mes DESC''')
        cancelamentos = consultar('''
            SELECT TO_CHAR(data_evento, 'YYYY-MM') AS mes, COUNT(*) AS cancelamentos
            FROM EVENTO_SISTEMA
            WHERE tipo_evento = 'CANCELAR_RESERVA'
            GROUP BY TO_CHAR(data_evento, 'YYYY-MM')
            ORDER BY mes DESC''')
        tipos = consultar('SELECT DISTINCT tipo_evento FROM EVENTO_SISTEMA ORDER BY tipo_evento')
        emails = consultar('SELECT email FROM UTILIZADOR ORDER BY email')
        # Fase 3: com o hint FULL(e) é mais rápido do que ir pelo índice (script 20, 3.1)
        historico = consultar('''
            SELECT /*+ FULL(e) */ e.id_evento, e.data_evento, u.email, e.tipo_evento, e.descricao
            FROM EVENTO_SISTEMA e
            JOIN UTILIZADOR u ON u.id_utilizador = e.id_utilizador
            WHERE (:email IS NULL OR u.email = LOWER(:email))
              AND (:tipo IS NULL OR e.tipo_evento = :tipo)
              AND (:de IS NULL OR e.data_evento >= TO_DATE(:de, 'YYYY-MM-DD'))
              AND (:ate IS NULL OR e.data_evento < TO_DATE(:ate, 'YYYY-MM-DD') + 1)
            ORDER BY e.data_evento DESC
            FETCH FIRST 100 ROWS ONLY''', email=f['email'], tipo=f['tipo'], de=data_iso(f['de']), ate=data_iso(f['ate']))
        # Fase 3: regra de risco (quebra brusca na procura) e últimas operações auditadas
        alertas = consultar('''
            SELECT rota, bilhetes_30_dias_anteriores AS antes, bilhetes_ultimos_30_dias AS agora, variacao_pct
            FROM V_ALERTA_QUEBRA_PROCURA
            WHERE alerta <> 'OK'
            ORDER BY variacao_pct''')
        auditoria = consultar('''
            SELECT data_operacao, tabela, operacao, id_registo, utilizador_app, linha_antiga, linha_nova
            FROM AUDITORIA
            ORDER BY id_auditoria DESC
            FETCH FIRST 20 ROWS ONLY''')
    except ErroBD as e:
        flash(str(e), 'erro')
        ocupacao = rotas = receitas = cancelamentos = tipos = historico = alertas = auditoria = emails = []
    return render_template('relatorios.html', f=f, ocupacao=ocupacao, rotas=rotas, receitas=receitas,
                           cancelamentos=cancelamentos, tipos=[t['tipo_evento'] for t in tipos],
                           emails=[u['email'] for u in emails],
                           historico=historico, alertas=alertas, auditoria=auditoria)


if __name__ == '__main__':
    app.run(debug=True)
