-- 084 (06/12/2026): Jornada — chance extra antes da Clase 1 (página /chance-extra).
-- A pessoa entra com o mesmo login da jornada (WhatsApp + nombre → jornada_jogadores) e digita a palavra-chave
-- enviada no grupo hoje às 20:00 (Montevidéu). Acertou → +1 chance, que já entra na contagem da /jornada.
-- Mesma regra da palavra das aulas: até 3 tentativas. Vale até o início da Clase 1 (07/12 20:00).

CREATE TABLE IF NOT EXISTS public.jornada_extras (
  lancamento_id bigint NOT NULL REFERENCES public.lancamentos(id),
  slug          text   NOT NULL,
  titulo        text   NOT NULL,
  palavra       text,
  libera_em     timestamptz NOT NULL,
  fecha_em      timestamptz,
  atualizado_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (lancamento_id, slug)
);

CREATE TABLE IF NOT EXISTS public.jornada_extra_respostas (
  lancamento_id  bigint NOT NULL,
  telefone_chave text   NOT NULL,
  slug           text   NOT NULL,
  ponto          boolean,            -- true = ganhou a chance; false = esgotou as 3 tentativas; null = em andamento
  resposta       text,
  erros          int    NOT NULL DEFAULT 0,
  criado_em      timestamptz NOT NULL DEFAULT now(),
  atualizado_em  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (lancamento_id, telefone_chave, slug),
  FOREIGN KEY (lancamento_id, slug) REFERENCES public.jornada_extras(lancamento_id, slug)
);

ALTER TABLE public.jornada_extras ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.jornada_extra_respostas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.jornada_extras, public.jornada_extra_respostas FROM anon, authenticated;

INSERT INTO public.jornada_extras (lancamento_id, slug, titulo, palavra, libera_em, fecha_em)
SELECT id, 'pre-clase', 'Chance extra', NULL, '2026-12-06 20:00-03', '2026-12-07 20:00-03'
  FROM public.lancamentos WHERE ativo ORDER BY id DESC LIMIT 1
ON CONFLICT (lancamento_id, slug) DO NOTHING;

-- Estado da chance extra para a página /chance-extra.
CREATE OR REPLACE FUNCTION public.jornada_extra_estado(p_telefone text, p_slug text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_jog jornada_jogadores;
  v_x jornada_extras;
  v_r jornada_extra_respostas;
BEGIN
  IF v_chave IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'telefone_invalido'); END IF;
  SELECT * INTO v_jog FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou'); END IF;
  SELECT * INTO v_x FROM jornada_extras WHERE lancamento_id = v_lanc AND slug = p_slug;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'erro', 'extra_invalida'); END IF;
  SELECT * INTO v_r FROM jornada_extra_respostas WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND slug = p_slug;
  RETURN jsonb_build_object(
    'ok', true, 'agora', now(), 'nome', v_jog.nome, 'telefone', v_jog.telefone,
    'extra', jsonb_build_object(
      'slug', v_x.slug, 'titulo', v_x.titulo, 'libera_em', v_x.libera_em, 'fecha_em', v_x.fecha_em,
      'status', CASE WHEN v_r.ponto THEN 'ganho'
                     WHEN v_r.ponto = false THEN 'perdido'
                     WHEN v_x.fecha_em IS NOT NULL AND now() >= v_x.fecha_em THEN 'fechada'
                     WHEN now() < v_x.libera_em THEN 'bloqueada'
                     ELSE 'pendente' END,
      'restantes', 3 - coalesce(v_r.erros, 0)));
END $$;

-- Tentativa da palavra-chave da chance extra (3 tentativas, como nas aulas).
CREATE OR REPLACE FUNCTION public.jornada_extra(p_telefone text, p_slug text, p_valor text)
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_x jornada_extras;
  v_r jornada_extra_respostas;
  v_erros int;
BEGIN
  IF v_chave IS NULL OR NOT EXISTS (SELECT 1 FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou');
  END IF;
  SELECT * INTO v_x FROM jornada_extras WHERE lancamento_id = v_lanc AND slug = p_slug;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'erro', 'extra_invalida'); END IF;
  IF now() < v_x.libera_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'bloqueada'); END IF;
  IF v_x.fecha_em IS NOT NULL AND now() >= v_x.fecha_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'fechada'); END IF;
  IF v_x.palavra IS NULL OR jornada_normalizar(p_valor) = '' THEN RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo'); END IF;

  SELECT * INTO v_r FROM jornada_extra_respostas WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND slug = p_slug;
  IF FOUND AND v_r.ponto IS NOT NULL THEN
    RETURN jornada_extra_estado(p_telefone, p_slug);  -- já ganhou ou já esgotou: só devolve o estado
  END IF;

  IF jornada_normalizar(p_valor) = jornada_normalizar(v_x.palavra) THEN
    INSERT INTO jornada_extra_respostas (lancamento_id, telefone_chave, slug, ponto, resposta)
    VALUES (v_lanc, v_chave, p_slug, true, left(p_valor, 200))
    ON CONFLICT (lancamento_id, telefone_chave, slug)
    DO UPDATE SET ponto = true, resposta = EXCLUDED.resposta, atualizado_em = now();
    RETURN jornada_extra_estado(p_telefone, p_slug) || jsonb_build_object('acao', jsonb_build_object('ponto', true));
  END IF;

  INSERT INTO jornada_extra_respostas (lancamento_id, telefone_chave, slug, erros, resposta)
  VALUES (v_lanc, v_chave, p_slug, 1, left(p_valor, 200))
  ON CONFLICT (lancamento_id, telefone_chave, slug)
  DO UPDATE SET erros = jornada_extra_respostas.erros + 1, resposta = EXCLUDED.resposta, atualizado_em = now()
  RETURNING erros INTO v_erros;
  IF v_erros >= 3 THEN
    UPDATE jornada_extra_respostas SET ponto = false WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND slug = p_slug;
    RETURN jornada_extra_estado(p_telefone, p_slug) || jsonb_build_object('ok', false, 'erro', 'sem_tentativas', 'restantes', 0);
  END IF;
  RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo', 'restantes', 3 - v_erros);
END $$;

REVOKE ALL ON FUNCTION public.jornada_extra_estado(text, text), public.jornada_extra(text, text, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.jornada_extra_estado(text, text), public.jornada_extra(text, text, text) TO service_role;

-- Jornada: a chance extra soma nos pontos e no total (12 das aulas + 1 por extra) e aparece em 'extras'.
CREATE OR REPLACE FUNCTION public.jornada_estado(p_telefone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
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
  -- + chances extras (ex.: palavra-chave da véspera da Clase 1)
  v_pontos := v_pontos + (SELECT count(*) FROM jornada_extra_respostas
                           WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND ponto);

  SELECT coalesce(jsonb_agg(x ORDER BY (x->>'aula')::int), '[]') INTO v_aulas FROM (
    SELECT jsonb_build_object(
      'aula', a.aula,
      'titulo', a.titulo,
      'libera_em', a.libera_em,
      'fecha_em', a.fecha_em,
      'pergunta_fecha_em', a.pergunta_fecha_em,
      'aviso_fecha_em', a.aviso_fecha_em,
      'palavra_libera_em', a.palavra_libera_em,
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
    'total', 12 + (SELECT count(*) FROM jornada_extras WHERE lancamento_id = v_lanc)::int,
    'extras', (SELECT coalesce(jsonb_agg(jsonb_build_object('slug', x.slug, 'titulo', x.titulo, 'ganho', coalesce(r.ponto, false)) ORDER BY x.libera_em), '[]'::jsonb)
                 FROM jornada_extras x
                 LEFT JOIN jornada_extra_respostas r ON r.lancamento_id = x.lancamento_id AND r.slug = x.slug AND r.telefone_chave = v_chave
                WHERE x.lancamento_id = v_lanc),
    'premio', (SELECT premio FROM jornada_aulas WHERE lancamento_id = v_lanc AND aula = 4),
    'aulas', v_aulas);
END $function$;

-- Prova social: a distribuição de chances também conta as extras.
CREATE OR REPLACE FUNCTION public.jornada_social()
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  WITH l AS (SELECT jornada_lancamento() AS id),
  pts AS (
    SELECT j.telefone_chave,
           count(e.telefone_chave) FILTER (WHERE e.ponto)
           + (SELECT count(*) FROM jornada_extra_respostas x WHERE x.lancamento_id = l.id AND x.telefone_chave = j.telefone_chave AND x.ponto) AS p
      FROM jornada_jogadores j
      JOIN l ON j.lancamento_id = l.id
      LEFT JOIN jornada_etapas e ON e.lancamento_id = l.id AND e.telefone_chave = j.telefone_chave
     GROUP BY j.telefone_chave, l.id),
  ev AS (
    SELECT initcap(split_part(btrim(j.nome), ' ', 1)) AS nome,
           CASE WHEN j.telefone LIKE '598%' THEN 'UY' WHEN j.telefone LIKE '595%' THEN 'PY'
                WHEN j.telefone LIKE '593%' THEN 'EC' WHEN j.telefone LIKE '54%'  THEN 'AR'
                WHEN j.telefone LIKE '55%'  THEN 'BR' WHEN j.telefone LIKE '56%'  THEN 'CL'
                WHEN j.telefone LIKE '52%'  THEN 'MX' WHEN j.telefone LIKE '57%'  THEN 'CO'
                WHEN j.telefone LIKE '51%'  THEN 'PE' WHEN j.telefone LIKE '58%'  THEN 'VE'
                WHEN j.telefone LIKE '34%'  THEN 'ES' WHEN j.telefone LIKE '1%'   THEN 'US' END AS pais,
           e.aula, e.etapa, e.criado_em AS em
      FROM (SELECT e.* FROM jornada_etapas e, l
             WHERE e.lancamento_id = l.id AND e.ponto
             ORDER BY e.criado_em DESC LIMIT 60) e
      JOIN jornada_jogadores j ON j.lancamento_id = e.lancamento_id AND j.telefone_chave = e.telefone_chave
     WHERE split_part(btrim(coalesce(j.nome, '')), ' ', 1) ~ '^[A-Za-zÁÉÍÓÚáéíóúÑñÜü]{2,20}$'
     ORDER BY e.criado_em DESC LIMIT 20)
  SELECT jsonb_build_object(
    'jogadores', (SELECT count(*) FROM pts),
    'completos', coalesce((
      SELECT jsonb_object_agg(aula, n) FROM (
        SELECT aula, count(*) AS n FROM (
          SELECT e.aula, e.telefone_chave FROM jornada_etapas e, l
           WHERE e.lancamento_id = l.id
           GROUP BY e.aula, e.telefone_chave HAVING count(*) = 3) c
        GROUP BY aula) t), '{}'::jsonb),
    'distribuicao', coalesce((SELECT jsonb_object_agg(p, n) FROM (SELECT p, count(*) AS n FROM pts GROUP BY p) d), '{}'::jsonb),
    'eventos', coalesce((SELECT jsonb_agg(to_jsonb(ev) ORDER BY ev.em DESC) FROM ev), '[]'::jsonb))
$function$;
