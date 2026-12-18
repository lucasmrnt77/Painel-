-- 091 · Inteligência (18/12/2026): números por lançamento para o dashboard executivo.
-- Só leitura: duas visões, nenhuma tabela alterada.
--
-- Regras (documentadas também na tela):
--   leads        = pessoas únicas (telefone normalizado) inscritas no lançamento (bd_leads)
--   compradores  = pessoas únicas com compra que conta (conta_compra) do produto, por telefone_pessoa
--                  (telefone da compra ou, sem ele, o do lead com o mesmo email)
--   investimento = soma de pc_ads_meta_anuncio_dia por lançamento (moeda da conta de anúncios)

CREATE OR REPLACE VIEW public.v_bd_inteligencia_edicao AS
WITH l AS (
  SELECT edicao_id, count(DISTINCT telefone)::int AS leads
    FROM public.bd_leads WHERE telefone IS NOT NULL GROUP BY edicao_id
), c AS (
  SELECT edicao_id,
         count(DISTINCT telefone_pessoa) FILTER (WHERE produto = 'ET')::int  AS compradores_et,
         count(DISTINCT telefone_pessoa) FILTER (WHERE produto = 'TPP')::int AS compradores_tpp,
         count(*) FILTER (WHERE produto = 'ET' AND valor_usd IS NULL)::int   AS compras_et_sem_valor
    FROM public.v_bd_compras
   WHERE conta_compra AND telefone_pessoa IS NOT NULL
   GROUP BY edicao_id
), a AS (
  SELECT CASE lancamento
           WHEN 'dezembro-25' THEN 'dez-2025' WHEN 'marco-26' THEN 'mar-2026' WHEN 'maio-26' THEN 'mai-2026'
           WHEN 'setembro-26' THEN 'set-2026' WHEN 'dezembro-26' THEN 'dez-2026' END AS codigo,
         round(sum(investimento)::numeric, 2) AS investimento
    FROM public.pc_ads_meta_anuncio_dia GROUP BY lancamento
)
SELECT e.id AS edicao_id, e.codigo, e.nome, e.inicio, e.lancamento_id, e.tem_leads, e.tem_compras,
       coalesce(l.leads, 0) AS leads,
       coalesce(c.compradores_et, 0) AS compradores_et,
       coalesce(c.compradores_tpp, 0) AS compradores_tpp,
       coalesce(c.compras_et_sem_valor, 0) AS compras_et_sem_valor,
       a.investimento
  FROM public.bd_edicoes e
  LEFT JOIN l ON l.edicao_id = e.id
  LEFT JOIN c ON c.edicao_id = e.id
  LEFT JOIN a ON a.codigo = e.codigo;

-- Carrinhos (checkout iniciado) de cada lançamento do painel, separando quem comprou (mesmos 8 últimos dígitos).
CREATE OR REPLACE VIEW public.v_bd_inteligencia_checkout AS
SELECT k.lancamento_id,
       count(DISTINCT k.telefone_chave)::int AS checkouts,
       count(DISTINCT k.telefone_chave) FILTER (WHERE EXISTS (
         SELECT 1 FROM public.v_bd_compras c JOIN public.bd_edicoes e ON e.id = c.edicao_id
          WHERE e.lancamento_id = k.lancamento_id AND c.conta_compra AND c.produto = 'ET'
            AND right(regexp_replace(coalesce(c.telefone_pessoa, ''), '\D', '', 'g'), 8) = k.telefone_chave))::int AS compraram
  FROM public.checkout_iniciados k
 GROUP BY k.lancamento_id;

GRANT SELECT ON public.v_bd_inteligencia_edicao, public.v_bd_inteligencia_checkout TO service_role;
