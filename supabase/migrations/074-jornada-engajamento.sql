-- 074 (01/12/2026): Jornada — engajamento.
-- 1) Prêmio do tesouro (texto editável no banco, na linha da aula 4). NULL = "premio sorpresa".
-- 2) Prova social: quantos jogadores e quantos completaram cada mundo (a API guarda 60 s em cache).
ALTER TABLE public.jornada_aulas ADD COLUMN IF NOT EXISTS premio text;

CREATE INDEX IF NOT EXISTS jornada_etapas_lanc_aula ON public.jornada_etapas (lancamento_id, aula, telefone_chave);

-- Contagem agregada (anônima): jogadores e completos (3 etapas feitas) por aula.
CREATE OR REPLACE FUNCTION public.jornada_social()
RETURNS jsonb LANGUAGE sql STABLE SET search_path = public AS $$
  WITH l AS (SELECT jornada_lancamento() AS id)
  SELECT jsonb_build_object(
    'jogadores', (SELECT count(*) FROM jornada_jogadores j, l WHERE j.lancamento_id = l.id),
    'completos', coalesce((
      SELECT jsonb_object_agg(aula, n) FROM (
        SELECT aula, count(*) AS n FROM (
          SELECT e.aula, e.telefone_chave FROM jornada_etapas e, l
           WHERE e.lancamento_id = l.id
           GROUP BY e.aula, e.telefone_chave HAVING count(*) = 3) c
        GROUP BY aula) t), '{}'::jsonb))
$$;
REVOKE ALL ON FUNCTION public.jornada_social() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.jornada_social() TO service_role;

-- Estado: mesmo da 073 + o texto do prêmio.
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
