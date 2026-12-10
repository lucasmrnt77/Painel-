-- Jornada: pontos por etapa e etapas por aula (dez/2026).
-- Clase 4: só palabra clave (5 chances) + pergunta (1 chance), sem a etapa 3 (sorteo).
-- As outras aulas continuam 1/1/1. Linhas antigas de jornada_etapas valem 1 ponto (default).

ALTER TABLE jornada_aulas ADD COLUMN IF NOT EXISTS pontos_etapas jsonb NOT NULL DEFAULT '{"1":1,"2":1,"3":1}'::jsonb;
ALTER TABLE jornada_etapas ADD COLUMN IF NOT EXISTS pontos smallint NOT NULL DEFAULT 1;

UPDATE jornada_aulas SET pontos_etapas = '{"1":5,"2":1}'::jsonb
 WHERE lancamento_id = 5 AND aula = 4;

-- ── registrar etapa ──────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.jornada_etapa(p_telefone text, p_aula integer, p_etapa integer, p_valor text)
 RETURNS jsonb LANGUAGE plpgsql SET search_path TO 'public'
AS $function$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_aula jornada_aulas;
  v_ponto boolean;
  v_novo boolean;
  v_estado jsonb;
  v_erros int;
  v_pts smallint;
BEGIN
  IF v_chave IS NULL OR NOT EXISTS (SELECT 1 FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou');
  END IF;
  SELECT * INTO v_aula FROM jornada_aulas WHERE lancamento_id = v_lanc AND aula = p_aula;
  IF NOT FOUND OR p_etapa NOT BETWEEN 1 AND 3 OR NOT (v_aula.pontos_etapas ? p_etapa::text) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'etapa_invalida');
  END IF;
  v_pts := (v_aula.pontos_etapas ->> p_etapa::text)::smallint;
  IF now() < v_aula.libera_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'bloqueada'); END IF;
  IF v_aula.fecha_em IS NOT NULL AND now() >= v_aula.fecha_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'fechada'); END IF;

  IF p_etapa = 1 THEN
    IF v_aula.palavra_libera_em IS NOT NULL AND now() < v_aula.palavra_libera_em THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'palavra_bloqueada');
    END IF;
    IF v_aula.palavra IS NULL OR jornada_normalizar(p_valor) = '' THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo');
    END IF;
    IF EXISTS (SELECT 1 FROM jornada_etapas WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND aula = p_aula AND etapa = 1) THEN
      v_ponto := false;
    ELSIF NOT EXISTS (SELECT 1 FROM unnest(string_to_array(v_aula.palavra, '|')) AS alt(v) WHERE jornada_normalizar(alt.v) <> '' AND jornada_normalizar(alt.v) = jornada_normalizar(p_valor)) THEN
      INSERT INTO jornada_tentativas (lancamento_id, telefone_chave, aula, erros)
      VALUES (v_lanc, v_chave, p_aula, 1)
      ON CONFLICT (lancamento_id, telefone_chave, aula)
      DO UPDATE SET erros = jornada_tentativas.erros + 1, atualizado_em = now()
      RETURNING erros INTO v_erros;
      IF v_erros < 3 THEN
        RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo', 'restantes', 3 - v_erros);
      END IF;
      INSERT INTO jornada_etapas (lancamento_id, telefone_chave, aula, etapa, ponto, resposta, pontos)
      VALUES (v_lanc, v_chave, p_aula, 1, false, left(p_valor, 200), v_pts)
      ON CONFLICT DO NOTHING;
      RETURN jornada_estado(p_telefone) || jsonb_build_object('ok', false, 'erro', 'sem_tentativas', 'restantes', 0);
    ELSE
      v_ponto := true;
    END IF;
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

  INSERT INTO jornada_etapas (lancamento_id, telefone_chave, aula, etapa, ponto, resposta, pontos)
  VALUES (v_lanc, v_chave, p_aula, p_etapa, v_ponto, left(p_valor, 200), v_pts)
  ON CONFLICT DO NOTHING;
  v_novo := FOUND;

  v_estado := jornada_estado(p_telefone);
  RETURN v_estado || jsonb_build_object('acao', jsonb_build_object('aula', p_aula, 'etapa', p_etapa, 'ponto', v_ponto AND v_novo, 'novo', v_novo, 'pontos', CASE WHEN v_ponto AND v_novo THEN v_pts ELSE 0 END));
END $function$;

-- ── estado do jogador ────────────────────────────────────────
CREATE OR REPLACE FUNCTION public.jornada_estado(p_telefone text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path TO 'public'
AS $function$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_jog jornada_jogadores;
  v_aulas jsonb;
  v_pontos int;
  v_total int;
BEGIN
  IF v_chave IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'telefone_invalido'); END IF;
  IF v_lanc IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_lancamento_ativo'); END IF;
  SELECT * INTO v_jog FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou'); END IF;

  SELECT coalesce(sum(pontos), 0) INTO v_pontos FROM jornada_etapas
   WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND ponto;
  v_pontos := v_pontos + (SELECT count(*) FROM jornada_extra_respostas
                           WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND ponto);

  SELECT coalesce(sum(v.valor::int), 0) INTO v_total
    FROM jornada_aulas a, jsonb_each_text(a.pontos_etapas) AS v(chave, valor)
   WHERE a.lancamento_id = v_lanc;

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
                 'pontos', e.pts,
                 'status', CASE WHEN j.ponto THEN 'ganho'
                                WHEN j.ponto = false THEN 'perdido'
                                WHEN a.fecha_em IS NOT NULL AND now() >= a.fecha_em THEN 'perdido'
                                WHEN e.n = 2 AND a.pergunta_fecha_em IS NOT NULL AND now() >= a.pergunta_fecha_em THEN 'perdido'
                                WHEN e.n = 3 AND a.aviso_fecha_em IS NOT NULL AND now() >= a.aviso_fecha_em THEN 'perdido'
                                ELSE 'pendente' END,
                 'resposta', CASE WHEN e.n = 2 THEN j.resposta END) ORDER BY e.n)
          FROM (SELECT k::int AS n, v::int AS pts FROM jsonb_each_text(a.pontos_etapas) AS t(k, v)) e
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
    'total', v_total,
    'extras', (SELECT coalesce(jsonb_agg(jsonb_build_object('slug', x.slug, 'titulo', x.titulo, 'ganho', coalesce(r.ponto, false)) ORDER BY x.libera_em), '[]'::jsonb)
                 FROM jornada_extras x
                 LEFT JOIN jornada_extra_respostas r ON r.lancamento_id = x.lancamento_id AND r.slug = x.slug AND r.telefone_chave = v_chave
                WHERE x.lancamento_id = v_lanc),
    'premio', (SELECT premio FROM jornada_aulas WHERE lancamento_id = v_lanc AND aula = 4),
    'aulas', v_aulas);
END $function$;

-- ── social (ranking e "completaram") ──────────────────────────
CREATE OR REPLACE FUNCTION public.jornada_social()
 RETURNS jsonb LANGUAGE sql STABLE SET search_path TO 'public'
AS $function$
  WITH l AS (SELECT jornada_lancamento() AS id),
  pts AS (
    SELECT j.telefone_chave,
           coalesce(sum(e.pontos) FILTER (WHERE e.ponto), 0)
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
           GROUP BY e.aula, e.telefone_chave, l.id
          HAVING count(*) = (SELECT count(*) FROM jornada_aulas a, jsonb_object_keys(a.pontos_etapas)
                              WHERE a.lancamento_id = l.id AND a.aula = e.aula)) c
        GROUP BY aula) t), '{}'::jsonb),
    'distribuicao', coalesce((SELECT jsonb_object_agg(p, n) FROM (SELECT p, count(*) AS n FROM pts GROUP BY p) d), '{}'::jsonb),
    'eventos', coalesce((SELECT jsonb_agg(to_jsonb(ev) ORDER BY ev.em DESC) FROM ev), '[]'::jsonb))
$function$;

-- ── view do painel (chances = soma dos pontos) ────────────────
CREATE OR REPLACE VIEW v_jornada_jogadores AS
 SELECT j.lancamento_id, j.nome, j.telefone, j.telefone_chave, j.inscrito, j.faixa_etaria, j.genero,
    j.criado_em, j.ultimo_acesso_em,
    (COALESCE(e.chances, 0))::integer AS chances,
    (COALESCE(e.c1, 0))::integer AS c1,
    (COALESCE(e.c2, 0))::integer AS c2,
    (COALESCE(e.c3, 0))::integer AS c3,
    (COALESCE(e.c4, 0))::integer AS c4,
    (COALESCE(e.etapas, 0))::integer AS etapas_feitas,
    e.ultima_etapa_em,
    ( SELECT i.email FROM inscricoes i
       WHERE i.lancamento_id = j.lancamento_id AND i.telefone_chave = j.telefone_chave AND i.email IS NOT NULL
       ORDER BY i.criado_em DESC LIMIT 1) AS email
   FROM jornada_jogadores j
   LEFT JOIN ( SELECT lancamento_id, telefone_chave,
            sum(pontos) FILTER (WHERE ponto) AS chances,
            sum(pontos) FILTER (WHERE ponto AND aula = 1) AS c1,
            sum(pontos) FILTER (WHERE ponto AND aula = 2) AS c2,
            sum(pontos) FILTER (WHERE ponto AND aula = 3) AS c3,
            sum(pontos) FILTER (WHERE ponto AND aula = 4) AS c4,
            count(*) AS etapas,
            max(criado_em) AS ultima_etapa_em
           FROM jornada_etapas
          GROUP BY lancamento_id, telefone_chave) e
     ON e.lancamento_id = j.lancamento_id AND e.telefone_chave = j.telefone_chave;
