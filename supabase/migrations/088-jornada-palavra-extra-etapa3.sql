-- 088 (aplicada em 12/12/2026): etapa 3 pode ser uma palavra-chave extra (ex.: "Profit" na Clase 4).
-- jornada_aulas.palavra_etapa3: variantes separadas por "|". Se preenchida, a etapa 3 valida a palavra
-- (tentativas ilimitadas, só grava quando acerta) em vez do aviso por link.
-- jornada_etapa: novo ramo ELSIF v_aula.palavra_etapa3 IS NOT NULL (ver o banco para a função completa).
-- jornada_estado: devolve 'etapa3_palavra' (boolean) em cada aula — nunca a palavra.
alter table public.jornada_aulas add column if not exists palavra_etapa3 text;

-- Dados da Clase 4 (lançamento 5):
-- update jornada_aulas set palavra='Equipo Resultados|Equiporesultados|Equipo de Resultados|Equipos Resultados',
--   palavra_libera_em=now(), palavra_etapa3='Profit|Profits', pontos_etapas='{"1":5,"2":1,"3":1}',
--   rotulo_etapa3='PALABRA CLAVE EXTRA' where lancamento_id=5 and aula=4;
