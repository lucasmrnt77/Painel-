-- 080 (01/12/2026): checkout da página /formacion (antes da seleção de país/pagamento).
-- Guarda nombre + WhatsApp de quem clica em "¡ACCEDER A LA FORMACIÓN!" para os closers
-- recuperarem quem não comprar. Uma linha por pessoa por lançamento (vezes = quantas vezes clicou).
-- Contato e nota dos closers ficam aqui também (a pessoa ainda não existe no painel de pagamentos).
BEGIN;

CREATE TABLE IF NOT EXISTS public.checkout_iniciados (
  id              bigserial PRIMARY KEY,
  lancamento_id   bigint NOT NULL REFERENCES public.lancamentos(id),
  telefone        text NOT NULL,
  telefone_chave  text NOT NULL,
  nome            text CHECK (char_length(nome) <= 80),
  origem          text NOT NULL CHECK (origem IN ('popup', 'jornada', 'automatico')),
  vezes           int NOT NULL DEFAULT 1,
  criado_em       timestamptz NOT NULL DEFAULT now(),
  ultimo_em       timestamptz NOT NULL DEFAULT now(),
  seguimiento     text CHECK (seguimiento IN ('Contactado', 'Sin respuesta', 'Descartado')),
  seguimiento_em  timestamptz,
  nota            text CHECK (char_length(nota) <= 2000),
  nota_em         timestamptz,
  UNIQUE (lancamento_id, telefone_chave)
);
ALTER TABLE public.checkout_iniciados ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.checkout_iniciados FROM PUBLIC, anon, authenticated;

-- Registro (chamado pelo servidor da página, via /api/captura/checkout).
CREATE OR REPLACE FUNCTION public.checkout_registrar(p_telefone text, p_nome text DEFAULT NULL, p_origem text DEFAULT 'popup')
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_nome text := nullif(left(btrim(coalesce(p_nome, '')), 80), '');
  v_origem text := CASE WHEN p_origem IN ('popup', 'jornada', 'automatico') THEN p_origem ELSE 'popup' END;
BEGIN
  IF v_chave IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'telefone_invalido'); END IF;
  IF v_lanc IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_lancamento_ativo'); END IF;
  INSERT INTO checkout_iniciados (lancamento_id, telefone, telefone_chave, nome, origem)
  VALUES (v_lanc, regexp_replace(p_telefone, '\D', '', 'g'), v_chave, v_nome, v_origem)
  ON CONFLICT (lancamento_id, telefone_chave) DO UPDATE
    SET vezes = checkout_iniciados.vezes + 1,
        ultimo_em = now(),
        nome = coalesce(EXCLUDED.nome, checkout_iniciados.nome);
  RETURN jsonb_build_object('ok', true);
END $$;

-- Lista para a aba Closers do painel de pagamentos (via /api/closer/checkouts).
-- Idade e gênero: da inscrição no evento (página de captura) ou da jornada.
CREATE OR REPLACE FUNCTION public.closer_checkouts()
RETURNS jsonb LANGUAGE sql STABLE SET search_path = public AS $$
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.criado_em), '[]'::jsonb) FROM (
    SELECT c.id, coalesce(c.nome, j.nome) AS nome, c.telefone, c.telefone_chave, c.origem, c.vezes,
           c.criado_em, c.ultimo_em, c.seguimiento, c.nota,
           coalesce(i.faixa_etaria, j.faixa_etaria) AS faixa_etaria,
           coalesce(i.genero, j.genero) AS genero
      FROM checkout_iniciados c
      LEFT JOIN jornada_jogadores j ON j.lancamento_id = c.lancamento_id AND j.telefone_chave = c.telefone_chave
      LEFT JOIN LATERAL (
        SELECT s.faixa_etaria, s.genero FROM inscricoes s
         WHERE s.lancamento_id = c.lancamento_id AND s.telefone_chave = c.telefone_chave
         ORDER BY (s.faixa_etaria IS NOT NULL AND s.genero IS NOT NULL) DESC, s.criado_em DESC
         LIMIT 1) i ON true
     WHERE c.lancamento_id = jornada_lancamento()
  ) x
$$;

-- Contato / nota do closer. p_nota NULL = não mexe na nota; '' = apaga.
CREATE OR REPLACE FUNCTION public.checkout_seguimiento(p_id bigint, p_seguimiento text DEFAULT NULL, p_mudar_seguimiento boolean DEFAULT false, p_nota text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
  IF p_mudar_seguimiento AND p_seguimiento IS NOT NULL AND p_seguimiento NOT IN ('Contactado', 'Sin respuesta', 'Descartado') THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'seguimiento_invalido');
  END IF;
  UPDATE checkout_iniciados SET
    seguimiento    = CASE WHEN p_mudar_seguimiento THEN p_seguimiento ELSE seguimiento END,
    seguimiento_em = CASE WHEN p_mudar_seguimiento THEN now() ELSE seguimiento_em END,
    nota           = CASE WHEN p_nota IS NOT NULL THEN nullif(left(p_nota, 2000), '') ELSE nota END,
    nota_em        = CASE WHEN p_nota IS NOT NULL THEN now() ELSE nota_em END
  WHERE id = p_id;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'erro', 'nao_encontrado'); END IF;
  RETURN jsonb_build_object('ok', true);
END $$;

REVOKE ALL ON FUNCTION public.checkout_registrar(text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.closer_checkouts() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.checkout_seguimiento(bigint, text, boolean, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.checkout_registrar(text, text, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.closer_checkouts() TO service_role;
GRANT EXECUTE ON FUNCTION public.checkout_seguimiento(bigint, text, boolean, text) TO service_role;
GRANT SELECT, INSERT, UPDATE ON public.checkout_iniciados TO service_role;
GRANT USAGE ON SEQUENCE public.checkout_iniciados_id_seq TO service_role;

COMMIT;
