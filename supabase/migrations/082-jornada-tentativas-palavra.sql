-- 082 (02/12/2026): Jornada — palavra-chave com 3 tentativas.
-- Cada erro conta (por pessoa e aula). No 1º e 2º erro volta 'tente_de_novo' com quantas
-- tentativas restam; no 3º a etapa 1 fica perdida (ponto = false, vermelha) e não aceita mais.
-- Palavra ainda não cadastrada (NULL) não conta como erro.
CREATE TABLE IF NOT EXISTS public.jornada_tentativas (
  lancamento_id bigint NOT NULL,
  telefone_chave text NOT NULL,
  aula int NOT NULL,
  erros int NOT NULL DEFAULT 0,
  atualizado_em timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (lancamento_id, telefone_chave, aula)
);
ALTER TABLE public.jornada_tentativas ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.jornada_tentativas FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.jornada_etapa(p_telefone text, p_aula int, p_etapa int, p_valor text)
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_aula jornada_aulas;
  v_ponto boolean;
  v_novo boolean;
  v_estado jsonb;
  v_erros int;
BEGIN
  IF v_chave IS NULL OR NOT EXISTS (SELECT 1 FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou');
  END IF;
  SELECT * INTO v_aula FROM jornada_aulas WHERE lancamento_id = v_lanc AND aula = p_aula;
  IF NOT FOUND OR p_etapa NOT BETWEEN 1 AND 3 THEN RETURN jsonb_build_object('ok', false, 'erro', 'etapa_invalida'); END IF;
  IF now() < v_aula.libera_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'bloqueada'); END IF;
  IF v_aula.fecha_em IS NOT NULL AND now() >= v_aula.fecha_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'fechada'); END IF;

  IF p_etapa = 1 THEN
    IF v_aula.palavra IS NULL OR jornada_normalizar(p_valor) = '' THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo');
    END IF;
    IF EXISTS (SELECT 1 FROM jornada_etapas WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND aula = p_aula AND etapa = 1) THEN
      v_ponto := false; -- já respondida (ganha ou perdida): não conta erro de novo
    ELSIF jornada_normalizar(p_valor) <> jornada_normalizar(v_aula.palavra) THEN
      INSERT INTO jornada_tentativas (lancamento_id, telefone_chave, aula, erros)
      VALUES (v_lanc, v_chave, p_aula, 1)
      ON CONFLICT (lancamento_id, telefone_chave, aula)
      DO UPDATE SET erros = jornada_tentativas.erros + 1, atualizado_em = now()
      RETURNING erros INTO v_erros;
      IF v_erros < 3 THEN
        RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo', 'restantes', 3 - v_erros);
      END IF;
      INSERT INTO jornada_etapas (lancamento_id, telefone_chave, aula, etapa, ponto, resposta)
      VALUES (v_lanc, v_chave, p_aula, 1, false, left(p_valor, 200))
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

  INSERT INTO jornada_etapas (lancamento_id, telefone_chave, aula, etapa, ponto, resposta)
  VALUES (v_lanc, v_chave, p_aula, p_etapa, v_ponto, left(p_valor, 200))
  ON CONFLICT DO NOTHING;
  v_novo := FOUND;

  v_estado := jornada_estado(p_telefone);
  RETURN v_estado || jsonb_build_object('acao', jsonb_build_object('aula', p_aula, 'etapa', p_etapa, 'ponto', v_ponto AND v_novo, 'novo', v_novo));
END $$;
