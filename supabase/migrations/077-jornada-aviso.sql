-- 077 (01/12/2026): Jornada — aviso da próxima live com prazo.
-- A etapa 3 ("activar notificación") só vale até aviso_fecha_em (19:30 do dia da próxima live).
-- Depois disso não pontua e fica vermelha, para quem não ativou antes não ganhar o ponto depois da live.
-- Aula 4 (tesouro) fica sem prazo próprio (NULL).
ALTER TABLE public.jornada_aulas ADD COLUMN IF NOT EXISTS aviso_fecha_em timestamptz;

UPDATE public.jornada_aulas a
   SET aviso_fecha_em = ((date_trunc('day', p.libera_em AT TIME ZONE 'America/Montevideo') + time '19:30') AT TIME ZONE 'America/Montevideo')
  FROM public.jornada_aulas p
 WHERE p.lancamento_id = a.lancamento_id AND p.aula = a.aula + 1
   AND a.aula BETWEEN 1 AND 3
   AND a.lancamento_id = (SELECT id FROM public.lancamentos WHERE ativo ORDER BY id DESC LIMIT 1);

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
      'aviso_fecha_em', a.aviso_fecha_em,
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
                                WHEN e.n = 3 AND a.aviso_fecha_em IS NOT NULL AND now() >= a.aviso_fecha_em THEN 'perdido'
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
    'nome', v_jog.nome,
    'telefone', v_jog.telefone,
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
    IF v_aula.aviso_fecha_em IS NOT NULL AND now() >= v_aula.aviso_fecha_em THEN
      RETURN jornada_estado(p_telefone) || jsonb_build_object('ok', false, 'erro', 'aviso_encerrado');
    END IF;
    v_ponto := true;
  END IF;

  INSERT INTO jornada_etapas (lancamento_id, telefone_chave, aula, etapa, ponto, resposta)
  VALUES (v_lanc, v_chave, p_aula, p_etapa, v_ponto, left(p_valor, 200))
  ON CONFLICT DO NOTHING;
  v_novo := FOUND;

  v_estado := jornada_estado(p_telefone);
  RETURN v_estado || jsonb_build_object('acao', jsonb_build_object('aula', p_aula, 'etapa', p_etapa, 'ponto', v_ponto AND v_novo, 'novo', v_novo));
END $$;
