import { estaLogado } from "@/lib/sessao";
import { db } from "@/lib/supabase";
import { escolherLancamento, listarResumos } from "@/lib/dados";
import { CAMPOS_JORNADA, filtrarJornada, MINIMOS_JORNADA, type JogadorJornada } from "@/lib/jornada-painel";
import { paisDoTelefone } from "@/lib/inscritos";

function csv(v: unknown): string {
  const s = v == null ? "" : String(v);
  // Neutraliza fórmulas ao abrir no Excel/Sheets
  const seguro = /^[=+\-@]/.test(s) ? `'${s}` : s;
  return /[",\n;]/.test(seguro) ? `"${seguro.replace(/"/g, '""')}"` : seguro;
}

/** GET /api/exportar/jornada?l=slug[&min=9][&ins=sim|nao][&q=] — CSV dos jogadores da jornada (precisa estar logado). */
export async function GET(req: Request) {
  if (!(await estaLogado())) return new Response("Não autorizado", { status: 401 });
  const url = new URL(req.url);
  const slug = url.searchParams.get("l");
  if (!slug) return new Response("Informe ?l=slug", { status: 400 });
  const lanc = escolherLancamento(await listarResumos(), slug);
  if (!lanc || lanc.slug !== slug) return new Response("Lançamento não encontrado", { status: 404 });

  const minN = Number(url.searchParams.get("min"));
  const min = (MINIMOS_JORNADA as readonly number[]).includes(minN) ? minN : undefined;
  const insP = url.searchParams.get("ins");
  const inscrito = insP === "sim" || insP === "nao" ? insP : undefined;
  const q = url.searchParams.get("q") ?? undefined;

  const linhas: JogadorJornada[] = [];
  const passo = 1000;
  for (let de = 0; ; de += passo) {
    const { data, error } = await filtrarJornada(
      db().from("v_jornada_jogadores").select(CAMPOS_JORNADA).eq("lancamento_id", lanc.lancamento_id),
      { min, inscrito, q },
    )
      .order("chances", { ascending: false })
      .order("telefone")
      .range(de, de + passo - 1);
    if (error) return new Response(error.message, { status: 500 });
    linhas.push(...((data ?? []) as unknown as JogadorJornada[]));
    if (!data || data.length < passo) break;
  }

  const colunas = ["nome", "telefone", "pais", "chances", "aula1", "aula2", "aula3", "aula4", "inscrito", "email", "faixa_etaria", "genero", "entrou_em", "ultima_etapa_em"];
  const corpo = [
    colunas.join(","),
    ...linhas.map((j) =>
      [j.nome, j.telefone, paisDoTelefone(j.telefone), j.chances, j.c1, j.c2, j.c3, j.c4, j.inscrito ? "sim" : "nao", j.email, j.faixa_etaria, j.genero, j.criado_em, j.ultima_etapa_em]
        .map(csv)
        .join(","),
    ),
  ].join("\n");
  const nome = `jornada-${slug}${min ? `-${min}mais` : ""}${inscrito ? `-inscrito-${inscrito}` : ""}.csv`;
  return new Response("﻿" + corpo, {
    headers: {
      "Content-Type": "text/csv; charset=utf-8",
      "Content-Disposition": `attachment; filename="${nome}"`,
      "Cache-Control": "no-store",
    },
  });
}
