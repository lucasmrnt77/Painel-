import "server-only";
import { unstable_cache } from "next/cache";

/**
 * Cache curto das leituras pesadas do painel (23/12/2026).
 *
 * Por quê: cada página refazia no banco as mesmas contas pesadas (resumo dos lançamentos,
 * séries, funil, base de leads) a cada clique e a cada atualização automática de 60 s.
 * Com o cache, a primeira pessoa paga a consulta e as próximas leem pronto, em milissegundos.
 *
 * O preço: o número pode ter até `segundos` de atraso. Ações do painel que mudam dados
 * (revalidatePath) limpam o cache na hora. Buscas e listas filtradas NÃO usam cache:
 * continuam sempre ao vivo.
 *
 * Só para funções sem cookies/headers dentro e com resultado em JSON puro (sem Map/Date).
 */
export function emCache<A extends unknown[], R>(nome: string, fn: (...args: A) => Promise<R>, segundos: number) {
  return unstable_cache(fn, ["painel", nome], { revalidate: segundos, tags: ["painel"] });
}
