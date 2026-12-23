-- 092 · v_leads mais rápida (23/12/2026)
--
-- Por quê: quase tudo do painel lê v_leads (direto ou por v_leads_analise,
-- v_resumo_lancamentos, v_recuperacao, v_serie_diaria, v_leads_funil, v_leads_anuncio).
-- A versão anterior carregava a linha inteira da inscrição (inclusive o payload em
-- jsonb) pela janela "uma linha por pessoa": a ordenação ia para o disco (~19 MB, duas
-- vezes) e site_da_inscricao() rodava 20 mil vezes por consulta. Uma página com 50
-- linhas levava ~700 ms; agora ~250 ms.
--
-- O que mudou (o RESULTADO é o mesmo, mesmas colunas, mesma ordem, mesmos tipos):
--   1. A janela usa só colunas estreitas (id, lançamento, telefone, datas); o resto
--      da inscrição entra depois, pela chave primária.
--   2. O "membro" (entrada no grupo) é ligado ainda na parte estreita.
--   3. O site é a MESMA regra de site_da_inscricao(), escrita por extenso: a função
--      tem SET search_path, o que impede o Postgres de "embutir" e custa uma chamada
--      por linha. ⚠ Se mudar site_da_inscricao(), mude aqui também.

CREATE OR REPLACE VIEW public.v_leads AS
WITH pessoa AS (
  SELECT i.id,
         i.lancamento_id,
         i.telefone_chave,
         count(*) OVER w AS n_envios,
         max(i.criado_em) OVER w AS ultimo_envio_em,
         bool_or(i.grupo_informado) OVER w AS grupo_informado_pessoa,
         row_number() OVER (PARTITION BY i.lancamento_id, (COALESCE(i.telefone_chave, 'id:'::text || i.id))
                            ORDER BY i.criado_em, i.id) AS ordem
    FROM public.inscricoes i
  WINDOW w AS (PARTITION BY i.lancamento_id, (COALESCE(i.telefone_chave, 'id:'::text || i.id)))
), membro AS (
  SELECT m_1.lancamento_id,
         m_1.telefone_chave,
         bool_or(m_1.no_grupo) AS no_grupo,
         min(m_1.primeira_entrada_em) AS entrou_em,
         max(m_1.saiu_em) AS saiu_em,
         string_agg(DISTINCT m_1.grupo_nome, ', '::text) AS grupos
    FROM public.membros_grupo m_1
   GROUP BY m_1.lancamento_id, m_1.telefone_chave
)
SELECT e.id AS inscricao_id,
       p.lancamento_id,
       l.slug AS lancamento_slug,
       e.nome,
       e.email,
       e.telefone,
       e.telefone_chave,
       e.utm_source,
       e.utm_medium,
       e.utm_campaign,
       e.utm_content,
       e.utm_term,
       e.pagina,
       e.criado_em AS inscrito_em,
       p.n_envios,
       p.ultimo_envio_em,
       m.entrou_em,
       m.saiu_em,
       m.grupos,
       COALESCE(m.no_grupo, false) OR m.telefone_chave IS NULL AND COALESCE(p.grupo_informado_pessoa, false) AS no_grupo,
       CASE
         WHEN e.telefone_chave IS NULL THEN 'telefone_invalido'::text
         WHEN m.no_grupo THEN 'no_grupo'::text
         WHEN m.telefone_chave IS NOT NULL THEN 'saiu'::text
         WHEN p.grupo_informado_pessoa IS TRUE THEN 'no_grupo'::text
         WHEN p.grupo_informado_pessoa IS FALSE THEN 'fora_do_grupo'::text
         WHEN (now() - e.criado_em) < make_interval(mins => l.minutos_reenvio) THEN 'aguardando'::text
         ELSE 'fora_do_grupo'::text
       END AS status,
       CASE
         WHEN m.entrou_em IS NOT NULL THEN round(EXTRACT(epoch FROM m.entrou_em - e.criado_em) / 60::numeric, 1)
         ELSE NULL::numeric
       END AS minutos_ate_entrar,
       e.origem,
       e.experiencia,
       e.landing,
       e.pagina_obrigado,
       e.pagina_captura,
       e.faixa_etaria,
       e.genero,
       e.resposta_dinheiro,
       CASE
         WHEN lower(COALESCE(e.payload ->> 'site', '')) = 'genjub'
           OR lower(COALESCE(e.payload ->> 'pagina_captura', '')) LIKE 'genjub%'
           OR lower(COALESCE(e.landing, '')) LIKE 'genjub%' THEN 'Gen-Jubilados'
         WHEN lower(COALESCE(e.payload ->> 'site', '')) = 'jubilar'
           OR lower(COALESCE(e.payload ->> 'pagina_captura', '')) LIKE 'jub%'
           OR lower(COALESCE(e.landing, '')) LIKE 'jub%' THEN 'Jubilar'
         WHEN e.pagina_captura = 'trader' THEN 'Trader'
         WHEN e.pagina_captura = 'nunca_operou' THEN 'General'
         ELSE '—'
       END AS site
  FROM pessoa p
  JOIN public.lancamentos l ON l.id = p.lancamento_id
  LEFT JOIN membro m ON m.lancamento_id = p.lancamento_id AND m.telefone_chave = p.telefone_chave
  JOIN public.inscricoes e ON e.id = p.id
 WHERE p.ordem = 1;
