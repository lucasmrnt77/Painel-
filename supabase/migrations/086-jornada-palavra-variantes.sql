-- 086 (09/12/2026): a palavra-chave pode ter variantes separadas por "|".
-- Vale se o que a pessoa escreveu bater com QUALQUER variante (sempre via jornada_normalizar:
-- sem maiúsculas, acentos, espaços nem pontuação). Clase 3: "falta lo mejor" e parecidas.

DO $mig$
DECLARE d text;
BEGIN
  d := pg_get_functiondef('public.jornada_etapa(text, integer, integer, text)'::regprocedure);
  IF position('string_to_array(v_aula.palavra' in d) = 0 THEN
    d := replace(d,
      'ELSIF jornada_normalizar(p_valor) <> jornada_normalizar(v_aula.palavra) THEN',
      'ELSIF NOT EXISTS (SELECT 1 FROM unnest(string_to_array(v_aula.palavra, ''|'')) AS alt(v) WHERE jornada_normalizar(alt.v) <> '''' AND jornada_normalizar(alt.v) = jornada_normalizar(p_valor)) THEN');
    IF position('string_to_array(v_aula.palavra' in d) = 0 THEN RAISE EXCEPTION 'trecho da comparação não encontrado'; END IF;
    EXECUTE d;
  END IF;
END $mig$;

UPDATE public.jornada_aulas
SET palavra = 'falta lo mejor|lo mejor falta|falta lo major|falta lo mejo|falta lo mejr|falta lo mjor|falta lo mejjor|falta lo meyor|falto lo mejor|falta el mejor|falta la mejor|falta los mejor|falta lo mejores|ya falta lo mejor|aun falta lo mejor',
    atualizado_em = now()
WHERE lancamento_id = 5 AND aula = 3;
