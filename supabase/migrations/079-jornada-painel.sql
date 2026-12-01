-- 079 (01/12/2026): Jornada — aba no painel com os dados e as chances de cada jogador.
-- Objetivo: separar os leads mais engajados para disparos pela API.
-- Uma linha por jogador: chances no total e por aula, inscrito, idade/gênero (não inscritos),
-- e-mail da inscrição (se houver), quando entrou e a última etapa feita.
CREATE OR REPLACE VIEW public.v_jornada_jogadores WITH (security_invoker = true) AS
SELECT j.lancamento_id,
       j.nome,
       j.telefone,
       j.telefone_chave,
       j.inscrito,
       j.faixa_etaria,
       j.genero,
       j.criado_em,
       j.ultimo_acesso_em,
       coalesce(e.chances, 0)::int AS chances,
       coalesce(e.c1, 0)::int AS c1,
       coalesce(e.c2, 0)::int AS c2,
       coalesce(e.c3, 0)::int AS c3,
       coalesce(e.c4, 0)::int AS c4,
       coalesce(e.etapas, 0)::int AS etapas_feitas,
       e.ultima_etapa_em,
       (SELECT i.email FROM public.inscricoes i
         WHERE i.lancamento_id = j.lancamento_id AND i.telefone_chave = j.telefone_chave AND i.email IS NOT NULL
         ORDER BY i.criado_em DESC LIMIT 1) AS email
  FROM public.jornada_jogadores j
  LEFT JOIN (
    SELECT lancamento_id, telefone_chave,
           count(*) FILTER (WHERE ponto) AS chances,
           count(*) FILTER (WHERE ponto AND aula = 1) AS c1,
           count(*) FILTER (WHERE ponto AND aula = 2) AS c2,
           count(*) FILTER (WHERE ponto AND aula = 3) AS c3,
           count(*) FILTER (WHERE ponto AND aula = 4) AS c4,
           count(*) AS etapas,
           max(criado_em) AS ultima_etapa_em
      FROM public.jornada_etapas
     GROUP BY lancamento_id, telefone_chave) e
    ON e.lancamento_id = j.lancamento_id AND e.telefone_chave = j.telefone_chave;

REVOKE ALL ON public.v_jornada_jogadores FROM PUBLIC, anon, authenticated;
GRANT SELECT ON public.v_jornada_jogadores TO service_role;
