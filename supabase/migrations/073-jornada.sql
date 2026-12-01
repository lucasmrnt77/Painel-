-- 073 (01/12/2026): Jornada das aulas (gamificação). 4 aulas × 3 etapas = 12 pontos.
-- Login = telefone (mesma chave de 8 dígitos das inscrições). A palavra-chave e a resposta
-- certa ficam só aqui no banco: a página nunca recebe esses dados.
-- Tudo amarrado ao lançamento (lancamento_id): não mistura funis nem lançamentos.

-- Conteúdo de cada aula (editável no banco; aula 1 com conteúdo de teste).
CREATE TABLE IF NOT EXISTS public.jornada_aulas (
  lancamento_id  bigint   NOT NULL REFERENCES public.lancamentos(id),
  aula           smallint NOT NULL CHECK (aula BETWEEN 1 AND 4),
  titulo         text     NOT NULL,
  libera_em      timestamptz NOT NULL,          -- antes disso: cadeado + contagem regressiva
  fecha_em       timestamptz,                   -- depois disso: o que faltou fica vermelho (NULL = nunca fecha)
  palavra        text,                          -- palavra-chave (comparação sem maiúscula/acento/espaço)
  pergunta       text,
  opcoes         jsonb    NOT NULL DEFAULT '[]', -- ["opção A", "opção B", ...]
  correta        smallint,                      -- índice (0 = primeira opção)
  link_etapa3    text,                          -- aulas 1-3: YouTube da próxima aula; aula 4: carrinho
  rotulo_etapa3  text,
  atualizado_em  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (lancamento_id, aula)
);

-- Quem entrou na jornada (inscrito ou não). Idade/gênero só de quem não é inscrito.
CREATE TABLE IF NOT EXISTS public.jornada_jogadores (
  id               bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  lancamento_id    bigint NOT NULL REFERENCES public.lancamentos(id),
  telefone_chave   text   NOT NULL,
  telefone         text   NOT NULL,
  inscrito         boolean NOT NULL DEFAULT false,
  faixa_etaria     text,
  genero           text,
  criado_em        timestamptz NOT NULL DEFAULT now(),
  ultimo_acesso_em timestamptz NOT NULL DEFAULT now(),
  UNIQUE (lancamento_id, telefone_chave)
);

-- Uma linha por etapa feita. ponto=false = pergunta respondida sem acerto (fica vermelha).
CREATE TABLE IF NOT EXISTS public.jornada_etapas (
  lancamento_id  bigint   NOT NULL,
  telefone_chave text     NOT NULL,
  aula           smallint NOT NULL CHECK (aula BETWEEN 1 AND 4),
  etapa          smallint NOT NULL CHECK (etapa BETWEEN 1 AND 3),
  ponto          boolean  NOT NULL,
  resposta       text,
  criado_em      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (lancamento_id, telefone_chave, aula, etapa)
);

ALTER TABLE public.jornada_aulas     ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.jornada_jogadores ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.jornada_etapas    ENABLE ROW LEVEL SECURITY;

-- Texto comparável: minúsculo, sem acento, só letras e números.
CREATE OR REPLACE FUNCTION public.jornada_normalizar(p text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE SET search_path = '' AS $$
  SELECT regexp_replace(
           translate(lower(coalesce(p, '')), 'áàâãäéèêëíìîïóòôõöúùûüñç', 'aaaaaeeeeiiiiooooouuuunc'),
           '[^a-z0-9]', '', 'g')
$$;

CREATE OR REPLACE FUNCTION public.jornada_lancamento()
RETURNS bigint LANGUAGE sql STABLE SET search_path = public AS $$
  SELECT id FROM lancamentos WHERE ativo ORDER BY id DESC LIMIT 1
$$;

-- Estado completo do jogador (sem palavra-chave nem resposta certa).
CREATE OR REPLACE FUNCTION public.jornada_estado(p_telefone text)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path = public AS $$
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
    'precisa_perfil', NOT v_jog.inscrito AND (v_jog.faixa_etaria IS NULL OR v_jog.genero IS NULL),
    'pontos', v_pontos,
    'total', 12,
    'aulas', v_aulas);
END $$;

-- Entrada pelo telefone: confere se é inscrito do lançamento ativo e registra o jogador.
CREATE OR REPLACE FUNCTION public.jornada_entrar(p_telefone text)
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_inscrito boolean;
BEGIN
  IF v_chave IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'telefone_invalido'); END IF;
  IF v_lanc IS NULL THEN RETURN jsonb_build_object('ok', false, 'erro', 'sem_lancamento_ativo'); END IF;
  SELECT EXISTS (SELECT 1 FROM inscricoes WHERE lancamento_id = v_lanc AND telefone_chave = v_chave) INTO v_inscrito;
  INSERT INTO jornada_jogadores (lancamento_id, telefone_chave, telefone, inscrito)
  VALUES (v_lanc, v_chave, telefone_digitos(p_telefone), v_inscrito)
  ON CONFLICT (lancamento_id, telefone_chave) DO UPDATE
    SET ultimo_acesso_em = now(),
        inscrito = jornada_jogadores.inscrito OR EXCLUDED.inscrito;
  RETURN jornada_estado(p_telefone);
END $$;

-- Idade e gênero de quem não é inscrito (mesmas opções da página de obrigado).
CREATE OR REPLACE FUNCTION public.jornada_perfil(p_telefone text, p_faixa_etaria text, p_genero text)
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
DECLARE v_lanc bigint := jornada_lancamento();
BEGIN
  IF p_faixa_etaria NOT IN ('menor_25','25_34','35_44','45_54','55_64','mayor_65')
     OR p_genero NOT IN ('hombre','mujer') THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'perfil_invalido');
  END IF;
  UPDATE jornada_jogadores SET faixa_etaria = p_faixa_etaria, genero = p_genero
   WHERE lancamento_id = v_lanc AND telefone_chave = telefone_chave(p_telefone);
  RETURN jornada_estado(p_telefone);
END $$;

-- Uma etapa. Etapa 1: palavra-chave (errada = tenta de novo, sem gravar).
-- Etapa 2: múltipla escolha, uma tentativa. Etapa 3: clique no link (ponto garantido).
CREATE OR REPLACE FUNCTION public.jornada_etapa(p_telefone text, p_aula int, p_etapa int, p_valor text)
RETURNS jsonb LANGUAGE plpgsql SET search_path = public AS $$
DECLARE
  v_lanc bigint := jornada_lancamento();
  v_chave text := telefone_chave(p_telefone);
  v_aula jornada_aulas;
  v_ponto boolean;
  v_novo boolean;
  v_estado jsonb;
BEGIN
  IF v_chave IS NULL OR NOT EXISTS (SELECT 1 FROM jornada_jogadores WHERE lancamento_id = v_lanc AND telefone_chave = v_chave) THEN
    RETURN jsonb_build_object('ok', false, 'erro', 'nao_entrou');
  END IF;
  SELECT * INTO v_aula FROM jornada_aulas WHERE lancamento_id = v_lanc AND aula = p_aula;
  IF NOT FOUND OR p_etapa NOT BETWEEN 1 AND 3 THEN RETURN jsonb_build_object('ok', false, 'erro', 'etapa_invalida'); END IF;
  IF now() < v_aula.libera_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'bloqueada'); END IF;
  IF v_aula.fecha_em IS NOT NULL AND now() >= v_aula.fecha_em THEN RETURN jsonb_build_object('ok', false, 'erro', 'fechada'); END IF;

  IF p_etapa = 1 THEN
    IF v_aula.palavra IS NULL OR jornada_normalizar(p_valor) <> jornada_normalizar(v_aula.palavra) OR jornada_normalizar(p_valor) = '' THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'tente_de_novo');
    END IF;
    v_ponto := true;
  ELSIF p_etapa = 2 THEN
    IF coalesce(p_valor, '') !~ '^\d{1,2}$' THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'opcao_invalida');
    END IF;
    IF p_valor::int >= jsonb_array_length(v_aula.opcoes) THEN
      RETURN jsonb_build_object('ok', false, 'erro', 'opcao_invalida');
    END IF;
    v_ponto := (p_valor::int = v_aula.correta);
  ELSE
    v_ponto := true;
  END IF;

  INSERT INTO jornada_etapas (lancamento_id, telefone_chave, aula, etapa, ponto, resposta)
  VALUES (v_lanc, v_chave, p_aula, p_etapa, v_ponto, left(p_valor, 200))
  ON CONFLICT DO NOTHING;
  v_novo := FOUND;

  v_estado := jornada_estado(p_telefone);
  RETURN v_estado || jsonb_build_object('acao', jsonb_build_object('aula', p_aula, 'etapa', p_etapa, 'ponto', v_ponto AND v_novo, 'novo', v_novo));
END $$;

REVOKE ALL ON FUNCTION public.jornada_estado(text), public.jornada_entrar(text), public.jornada_perfil(text, text, text),
  public.jornada_etapa(text, int, int, text), public.jornada_lancamento(), public.jornada_normalizar(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.jornada_estado(text), public.jornada_entrar(text), public.jornada_perfil(text, text, text),
  public.jornada_etapa(text, int, int, text), public.jornada_lancamento(), public.jornada_normalizar(text) TO service_role;

-- Conteúdo inicial (lançamento ativo). Aula 1 liberada para teste; datas das aulas 2-4 provisórias.
INSERT INTO public.jornada_aulas (lancamento_id, aula, titulo, libera_em, fecha_em, palavra, pergunta, opcoes, correta, link_etapa3, rotulo_etapa3)
SELECT l.id, v.aula, v.titulo, v.libera_em, v.fecha_em, v.palavra, v.pergunta, v.opcoes::jsonb, v.correta, v.link, v.rotulo
FROM (SELECT id FROM public.lancamentos WHERE ativo ORDER BY id DESC LIMIT 1) l
CROSS JOIN (VALUES
  (1, 'Clase 1', '2026-12-01 00:00-03'::timestamptz, '2026-12-08 20:00-03'::timestamptz, 'teste',
     '¿Qué hace un trader?', '["Compra y vende activos en el mercado financiero", "Repara computadoras", "Diseña páginas web"]', 0,
     'https://youtube.com/live/SLlCWOuDYvM', 'ACTIVAR NOTIFICACION DE LA CLASE 2'),
  (2, 'Clase 2', '2026-12-08 20:00-03'::timestamptz, '2026-12-09 20:00-03'::timestamptz, NULL, NULL, '[]', NULL,
     NULL, 'ACTIVAR NOTIFICACION DE LA CLASE 3'),
  (3, 'Clase 3', '2026-12-09 20:00-03'::timestamptz, '2026-12-10 20:00-03'::timestamptz, NULL, NULL, '[]', NULL,
     NULL, 'ACTIVAR NOTIFICACION DE LA CLASE 4'),
  (4, 'Clase 4', '2026-12-10 20:00-03'::timestamptz, '2026-12-13 23:59-03'::timestamptz, NULL, NULL, '[]', NULL,
     NULL, 'ABRIR EL TESORO')
) AS v(aula, titulo, libera_em, fecha_em, palavra, pergunta, opcoes, correta, link, rotulo)
ON CONFLICT (lancamento_id, aula) DO NOTHING;
