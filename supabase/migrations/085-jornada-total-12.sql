-- 085 (06/12/2026): "Chances por ganar" volta a 12 (só as aulas). A chance extra soma só nas chances
-- acumuladas, para quem não fez a extra não sentir que tem uma chance a menos. Já aplicada no banco.
DO $$ DECLARE d text; BEGIN
  d := pg_get_functiondef('public.jornada_estado(text)'::regprocedure);
  d := replace(d, '''total'', 12 + (SELECT count(*) FROM jornada_extras WHERE lancamento_id = v_lanc)::int', '''total'', 12');
  EXECUTE d;
END $$;
