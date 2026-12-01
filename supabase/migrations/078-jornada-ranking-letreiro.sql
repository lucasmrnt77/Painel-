-- 078 (01/12/2026): Jornada — posição no sorteio e letreiro de eventos reais.
-- jornada_social() (a API guarda 60 s em cache) passa a devolver também:
--   distribuicao: {"<chances>": <jogadores>} → a página calcula "Tenés más chances que el X%"
--                 sem mostrar o tamanho do sorteio;
--   eventos: os 20 últimos pontos reais (só primeiro nome + país pelo DDI; nunca telefone).
--            Nome só com letras (2 a 20); fora disso o evento não aparece.
CREATE INDEX IF NOT EXISTS jornada_etapas_lanc_recente ON public.jornada_etapas (lancamento_id, criado_em DESC);

CREATE OR REPLACE FUNCTION public.jornada_social()
RETURNS jsonb LANGUAGE sql STABLE SET search_path = public AS $$
  WITH l AS (SELECT jornada_lancamento() AS id),
  pts AS (
    SELECT j.telefone_chave, count(e.telefone_chave) FILTER (WHERE e.ponto) AS p
      FROM jornada_jogadores j
      JOIN l ON j.lancamento_id = l.id
      LEFT JOIN jornada_etapas e ON e.lancamento_id = l.id AND e.telefone_chave = j.telefone_chave
     GROUP BY j.telefone_chave),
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
$$;
REVOKE ALL ON FUNCTION public.jornada_social() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.jornada_social() TO service_role;
