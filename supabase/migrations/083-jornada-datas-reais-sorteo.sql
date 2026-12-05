-- 083 (05/12/2026): Jornada — datas reais das aulas e live do sorteo.
-- Aulas às 20:00 (Montevidéu): 07, 08, 09 e 10/12.
--  * Pergunta: só ao vivo, até 2 h depois do início.
--  * Aviso (etapa 3) das aulas 1-3: até 19:30 do dia da aula seguinte. Palavra-chave: até o início da aula seguinte.
--  * Aula 4: a palavra-chave só é liberada no domingo 13/12 às 20:00, na live do sorteo (coluna nova palavra_libera_em).
--    A etapa 3 da aula 4 passa a ser o aviso da live do sorteo (link entra quando estiver pronto; sem link = "DISPONIBLE PRONTO").
--    Aula 4 fecha domingo 13/12 às 23:59.
ALTER TABLE public.jornada_aulas ADD COLUMN IF NOT EXISTS palavra_libera_em timestamptz;

UPDATE public.jornada_aulas a SET
  libera_em         = v.libera,
  fecha_em          = v.fecha,
  pergunta_fecha_em = v.libera + interval '2 hours',
  aviso_fecha_em    = v.aviso,
  palavra_libera_em = v.palavra,
  link_etapa3       = CASE WHEN a.aula = 4 THEN NULL ELSE a.link_etapa3 END,
  rotulo_etapa3     = CASE WHEN a.aula = 4 THEN 'ACTIVAR NOTIFICACION DE LA LIVE DEL SORTEO' ELSE a.rotulo_etapa3 END,
  atualizado_em     = now()
FROM (VALUES
  (1, '2026-12-07 20:00-03'::timestamptz, '2026-12-08 20:00-03'::timestamptz, '2026-12-08 19:30-03'::timestamptz, NULL::timestamptz),
  (2, '2026-12-08 20:00-03'::timestamptz, '2026-12-09 20:00-03'::timestamptz, '2026-12-09 19:30-03'::timestamptz, NULL::timestamptz),
  (3, '2026-12-09 20:00-03'::timestamptz, '2026-12-10 20:00-03'::timestamptz, '2026-12-10 19:30-03'::timestamptz, NULL::timestamptz),
  (4, '2026-12-10 20:00-03'::timestamptz, '2026-12-13 23:59-03'::timestamptz, NULL::timestamptz,                   '2026-12-13 20:00-03'::timestamptz)
) AS v(aula, libera, fecha, aviso, palavra)
WHERE a.aula = v.aula
  AND a.lancamento_id = (SELECT id FROM public.lancamentos WHERE ativo ORDER BY id DESC LIMIT 1);

-- Estado: expõe palavra_libera_em (o front mostra "se libera el domingo… en la live del sorteo").
CREATE OR REPLACE FUNCTION public.jornada_estado(p_telefone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE
 SET search_path TO 'public'
AS $function$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_jog jornada_jogadores;
  v_aulas jsonb;
  v_pontos int;
BEGIN
  IF v_chave IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'telefone_invalido'); END IF;
  IF v_lanc IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_lancamento_ativo'); END IF;
  SELECT * INTO v_jog FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou'); END IF;

  SELECT count(*) INTO v_pontos FROM jornada_etapas
   WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND ponto;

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
                 'status', CASE WHEN j.ponto THEN 'ganho'
                                WHEN j.ponto = false THEN 'perdido'
                                WHEN a.fecha_em IS NOT NULL AND now() >= a.fecha_em THEN 'perdido'
                                WHEN e.n = 2 AND a.pergunta_fecha_em IS NOT NULL AND now() >= a.pergunta_fecha_em THEN 'perdido'
                                WHEN e.n = 3 AND a.aviso_fecha_em IS NOT NULL AND now() >= a.aviso_fecha_em THEN 'perdido'
                                ELSE 'pendente' END,
                 'resposta', CASE WHEN e.n = 2 THEN j.resposta END) ORDER BY e.n)
          FROM generate_series(1, 3) AS e(n)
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
    'total', 12,
    'premio', (SELECT premio FROM jornada_aulas WHERE lancamento_id = v_lanc AND aula = 4),
    'aulas', v_aulas);
END $function$;

-- Etapa: palavra-chave recusada antes de palavra_libera_em (não conta tentativa).
CREATE OR REPLACE FUNCTION public.jornada_etapa(p_telefone text, p_aula integer, p_etapa integer, p_valor text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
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
    IF v_aula.palavra_libera_em IS NOT NULL AND now() < v_aula.palavra_libera_em THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'palavra_bloqueada');
    END IF;
    IF v_aula.palavra IS NULL OR jornada_normalizar(p_valor) = '' THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo');
    END IF;
    IF EXISTS (SELECT 1 FROM jornada_etapas WHERE lancamento_id = v_lanc AND telefone_chave = v_chave AND aula = p_aula AND etapa = 1) THEN
      v_ponto := false;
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
END $function$;

-- Etapa 3 das aulas 1-3 abre o YouTube da aula SEGUINTE (estava tudo no link da aula 1).
UPDATE public.jornada_aulas SET link_etapa3 = CASE aula WHEN 1 THEN 'https://youtube.com/live/sk8Yau6Z6ls'
                                                      WHEN 2 THEN 'https://youtube.com/live/SvNc1EYdkyE'
                                                      WHEN 3 THEN 'https://youtube.com/live/MlV9YFIcBL8' END,
       atualizado_em = now()
 WHERE aula IN (1, 2, 3)
   AND lancamento_id = (SELECT id FROM public.lancamentos WHERE ativo ORDER BY id DESC LIMIT 1);
