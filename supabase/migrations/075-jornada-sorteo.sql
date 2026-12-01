-- 075 (01/12/2026): Jornada — formato sorteio.
-- 1) Nome do jogador (pedido junto com o WhatsApp na primeira entrada).
-- 2) Pergunta só ao vivo: pergunta_fecha_em. Depois disso não aceita resposta (replay não responde)
--    e a etapa 2 de quem não respondeu fica vermelha. Palavra-chave e aviso seguem até fecha_em.
-- 3) Prêmio: "La cuenta con 25.000 USD".
ALTER TABLE public.jornada_jogadores ADD COLUMN IF NOT EXISTS nome text;
ALTER TABLE public.jornada_aulas ADD COLUMN IF NOT EXISTS pergunta_fecha_em timestamptz;

UPDATE public.jornada_aulas SET premio = 'La cuenta con 25.000 USD'
 WHERE aula = 4 AND lancamento_id = (SELECT id FROM public.lancamentos WHERE ativo ORDER BY id DESC LIMIT 1);
-- Provisório: aula 1 (teste) até hoje 23:59; aulas 2-4: 2 h depois do início.
UPDATE public.jornada_aulas SET pergunta_fecha_em = CASE WHEN aula = 1 THEN '2026-12-01 23:59-03'::timestamptz
                                                          ELSE libera_em + interval '2 hours' END
 WHERE pergunta_fecha_em IS NULL
   AND lancamento_id = (SELECT id FROM public.lancamentos WHERE ativo ORDER BY id DESC LIMIT 1);

DROP FUNCTION IF EXISTS public.jornada_entrar(text);
CREATE OR REPLACE FUNCTION public.jornada_entrar(p_telefone text, p_nome text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_nome text := nullif(left(btrim(coalesce(p_nome, '')), 80), '');
  v_inscrito boolean;
BEGIN
  IF v_chave IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'telefone_invalido'); END IF;
  IF v_lanc IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_lancamento_ativo'); END IF;
  SELECT EXISTS (SELECT 1 FROM inscricoes WHERE lancamento_id = v_lanc AND telefone_chave = v_chave) INTO v_inscrito;
  INSERT INTO jornada_jogadores (lancamento_id, telefone_chave, telefone, inscrito, nome)
  VALUES (v_lanc, v_chave, telefone_digitos(p_telefone), v_inscrito, v_nome)
  ON CONFLICT (lancamento_id, telefone_chave) DO UPDATE
    SET ultimo_acesso_em = now(),
        inscrito = jornada_jogadores.inscrito OR EXCLUDED.inscrito,
        nome = coalesce(EXCLUDED.nome, jornada_jogadores.nome);
  RETURN jornada_estado(p_telefone);
END $$;
REVOKE ALL ON FUNCTION public.jornada_entrar(text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.jornada_entrar(text, text) TO service_role;

CREATE OR REPLACE FUNCTION public.jornada_estado(p_telefone text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_jog jornada_jogadores;
  v_aulas jsonb;
  v_pontos int;
BEGIN
  IF v_chave IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'telefone_invalido'); END IF;
  IF v_lanc IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_lancamento_ativo'); END IF;
  SELECT * INTO v_jog FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou'); END IF;

  SELECT count(*) INTO v_pontos FROM jornada_etapas
   WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND ponto;

  SELECT coalesce(jsonb_agg(x ORDER BY (x->>'aula')::int), '[]') INTO v_aulas FROM (
    SELECT jsonb_build_object(
      'aula', a.aula,
      'titulo', a.titulo,
      'libera_em', a.libera_em,
      'fecha_em', a.fecha_em,
      'pergunta_fecha_em', a.pergunta_fecha_em,
      'estado', CASE WHEN now() < a.libera_em THEN 'bloqueada'
                     WHEN a.fecha_em IS NOT NULL AND now() >= a.fecha_em THEN 'fechada'
                     ELSE 'aberta' END,
      'pergunta', CASE WHEN now() >= a.libera_em THEN a.pergunta END,
      'opcoes',   CASE WHEN now() >= a.libera_em THEN a.opcoes ELSE '[]'::jsonb END,
      'link_etapa3',   CASE WHEN now() >= a.libera_em THEN a.link_etapa3 END,
      'rotulo_etapa3', a.rotulo_etapa3,
      'etapas', (
        SELECT jsonb_agg(jsonb_build_object(
                 'etapa', e.n,
                 'status', CASE WHEN j.ponto THEN 'ganho'
                                WHEN j.ponto = false THEN 'perdido'
                                WHEN a.fecha_em IS NOT NULL AND now() >= a.fecha_em THEN 'perdido'
                                WHEN e.n = 2 AND a.pergunta_fecha_em IS NOT NULL AND now() >= a.pergunta_fecha_em THEN 'perdido'
                                ELSE 'pendente' END,
                 'resposta', CASE WHEN e.n = 2 THEN j.resposta END) ORDER BY e.n)
          FROM generate_series(1, 3) AS e(n)
          LEFT JOIN jornada_etapas j
            ON j.lancamento_id = v_lanc AND j.telefone_chave = v_chave AND j.aula = a.aula AND j.etapa = e.n)
    ) AS x
    FROM jornada_aulas a WHERE a.lancamento_id = v_lanc
  ) s;

  RETURN jsonb_build_object(
    'ok', true,
    'agora', now(),
    'inscrito', v_jog.inscrito,
    'precisa_perfil', NOT v_jog.inscrito AND (v_jog.faixa_etaria IS NULL OR v_jog.genero IS NULL),
    'pontos', v_pontos,
    'total', 12,
    'premio', (SELECT premio FROM jornada_aulas WHERE lancamento_id = v_lanc AND aula = 4),
    'aulas', v_aulas);
END $$;

CREATE OR REPLACE FUNCTION public.jornada_etapa(p_telefone text, p_aula int, p_etapa int, p_valor text)
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_aula jornada_aulas;
  v_ponto boolean;
  v_novo boolean;
  v_estado jsonb;
BEGIN
  IF v_chave IS NULL OR NOT EXISTS (SELECT 1 FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou');
  END IF;
  SELECT * INTO v_aula FROM jornada_aulas WHERE lancamento_id = v_lanc AND aula = p_aula;
  IF NOT FOUND OR p_etapa NOT BETWEEN 1 AND 3 THEN RETURN jsonb_build_object('ok', false, 'erro', 'etapa_invalida'); END IF;
  IF now() < v_aula.libera_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'bloqueada'); END IF;
  IF v_aula.fecha_em IS NOT NULL AND now() >= v_aula.fecha_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'fechada'); END IF;

  IF p_etapa = 1 THEN
    IF v_aula.palavra IS NULL OR jornada_normalizar(p_valor) <> jornada_normalizar(v_aula.palavra) OR jornada_normalizar(p_valor) = '' THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo');
    END IF;
    v_ponto := true;
  ELSIF p_etapa = 2 THEN
    IF v_aula.pergunta_fecha_em IS NOT NULL AND now() >= v_aula.pergunta_fecha_em THEN
      RETURN jornada_estado(p_telefone) || jsonb_build_object('ok', false, 'erro', 'pergunta_encerrada');
    END IF;
    IF coalesce(p_valor, '') !~ '^\d{1,2}$' THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'opcao_invalida');
    END IF;
    IF p_valor::int >= jsonb_array_length(v_aula.opcoes) THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'opcao_invalida');
    END IF;
    v_ponto := (p_valor::int = v_aula.correta);
  ELSE
    v_ponto := true;
  END IF;

  INSERT INTO jornada_etapas (lancamento_id, telefone_chave, aula, etapa, ponto, resposta)
  VALUES (v_lanc, v_chave, p_aula, p_etapa, v_ponto, left(p_valor, 200))
  ON CONFLICT DO NOTHING;
  v_novo := FOUND;

  v_estado := jornada_estado(p_telefone);
  RETURN v_estado || jsonb_build_object('acao', jsonb_build_object('aula', p_aula, 'etapa', p_etapa, 'ponto', v_ponto AND v_novo, 'novo', v_novo));
END $$;
