-- 081 (02/12/2026): Jornada — nome fixo por número.
-- 1) jornada_consultar(telefone): o login pergunta se o número já jogou e recebe só o PRIMEIRO nome
--    (para preencher e travar o campo, sem expor o nome completo de quem digitar um número qualquer).
-- 2) jornada_entrar: quem já tem nome não troca mais (antes, o nome novo substituía o antigo).
CREATE OR REPLACE FUNCTION public.jornada_consultar(p_telefone text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_nome text;
BEGIN
  IF v_chave IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'telefone_invalido'); END IF;
  IF v_lanc IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_lancamento_ativo'); END IF;
  SELECT nome INTO v_nome FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', true, 'existe', false); END IF;
  RETURN jsonb_build_object('ok', true, 'existe', true, 'nome', nullif(split_part(btrim(coalesce(v_nome, '')), ' ', 1), ''));
END $$;
REVOKE ALL ON FUNCTION public.jornada_consultar(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.jornada_consultar(text) TO service_role;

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
        nome = coalesce(jornada_jogadores.nome, EXCLUDED.nome);  -- nome já cadastrado não muda
  RETURN jornada_estado(p_telefone);
END $$;
