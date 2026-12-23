import "server-only";
import { db } from "./supabase";

/** Jornada (sorteo): jogadores e chances, para separar os leads mais engajados (disparos pela API). */
export type JogadorJornada = {
  nome: string | null;
  telefone: string;
  inscrito: boolean;
  faixa_etaria: string | null;
  genero: string | null;
  email: string | null;
  chances: number;
  c1: number;
  c2: number;
  c3: number;
  c4: number;
  criado_em: string;
  ultimo_acesso_em: string;
  ultima_etapa_em: string | null;
};

export const CAMPOS_JORNADA =
  "nome, telefone, inscrito, faixa_etaria, genero, email, chances, c1, c2, c3, c4, criado_em, ultimo_acesso_em, ultima_etapa_em";

export const MINIMOS_JORNADA = [1, 3, 6, 9, 12] as const;

export type FiltroJornada = { min?: number; inscrito?: "sim" | "nao"; q?: string };

/** Aplica os filtros da aba (mínimo de chances, inscrito, busca por nome/telefone). */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export function filtrarJornada<T extends { gte: any; eq: any; or: any; ilike: any }>(c: T, f: FiltroJornada): T {
  let q = c;
  if (f.min) q = q.gte("chances", f.min);
  if (f.inscrito) q = q.eq("inscrito", f.inscrito === "sim");
  const texto = (f.q ?? "").trim();
  const digitos = texto.replace(/\D/g, "");
  // Só número = telefone; com letra = nome (23/12/2026: "maria2024" não vira busca de telefone).
  if (!/\p{L}/u.test(texto) && digitos.length >= 4) q = q.ilike("telefone", `%${digitos}%`);
  else if (texto) q = q.ilike("nome", `%${texto.replace(/[%_,()]/g, " ").trim()}%`);
  return q;
}

/** Resumo do lançamento: quantos jogam e quantos têm N+ chances. */
export async function resumoJornada(lancamentoId: number) {
  const linhas: { chances: number; inscrito: boolean }[] = [];
  const passo = 1000;
  for (let de = 0; ; de += passo) {
    const { data, error } = await db()
      .from("v_jornada_jogadores")
      .select("chances, inscrito")
      .eq("lancamento_id", lancamentoId)
      .range(de, de + passo - 1);
    if (error) throw new Error(error.message);
    linhas.push(...((data ?? []) as typeof linhas));
    if (!data || data.length < passo) break;
  }
  const total = linhas.length;
  const soma = linhas.reduce((a, l) => a + l.chances, 0);
  const comMin = (n: number) => linhas.filter((l) => l.chances >= n).length;
  return {
    total,
    inscritos: linhas.filter((l) => l.inscrito).length,
    media: total ? soma / total : 0,
    porMinimo: Object.fromEntries(MINIMOS_JORNADA.map((n) => [n, comMin(n)])) as Record<number, number>,
  };
}

export async function listarJornada(lancamentoId: number, f: FiltroJornada, pagina: number, porPagina: number) {
  const de = (pagina - 1) * porPagina;
  const c = filtrarJornada(
    db().from("v_jornada_jogadores").select(CAMPOS_JORNADA, { count: "exact" }).eq("lancamento_id", lancamentoId),
    f,
  )
    .order("chances", { ascending: false })
    .order("ultima_etapa_em", { ascending: false, nullsFirst: false })
    .range(de, de + porPagina - 1);
  const { data, error, count } = await c;
  if (error) throw new Error(error.message);
  return { linhas: (data ?? []) as unknown as JogadorJornada[], total: count ?? 0, pagina };
}
