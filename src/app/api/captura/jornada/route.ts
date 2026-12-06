import { NextResponse } from "next/server";
import { env } from "@/lib/env";
import { db } from "@/lib/supabase";
import { tokenValido } from "@/lib/seguranca";
import { lerCorpo, CorpoGrandeDemais } from "@/lib/corpo";

/**
 * POST /api/captura/jornada  (header x-api-token = CAPTURA_TOKEN)
 * Jornada das aulas (gamificação, dez/2026). Chamado só pelo servidor da página
 * do General (/jornada). A palavra-chave e a resposta certa ficam no banco.
 *
 * Corpo: { acao: "entrar" | "consultar" | "estado" | "perfil" | "etapa" | "extra_estado" | "extra", telefono, nombre?, aula?, etapa?, valor?, edad?, genero?, slug? }
 * "extra_estado" / "extra": chance extra fora das aulas (ex.: palavra-chave da véspera da Clase 1, página /chance-extra).
 */
const STATUS: Record<string, number> = {
  telefone_invalido: 400,
  perfil_invalido: 400,
  etapa_invalida: 400,
  opcao_invalida: 400,
  nao_entrou: 404,
  extra_invalida: 400,
  sem_lancamento_ativo: 409,
};

// Prova social (quantos jogam / completaram cada mundo): 60 s de cache por instância,
// para não recalcular a cada acesso quando milhares de pessoas entram juntas.
let social: { dados: unknown; em: number } | null = null;
async function socialEmCache() {
  if (social && Date.now() - social.em < 60_000) return social.dados;
  const { data, error } = await db().rpc("jornada_social");
  if (error) {
    console.error("[captura/jornada] social", error.message);
    return social?.dados ?? null;
  }
  social = { dados: data, em: Date.now() };
  return data;
}

const txt = (v: unknown, max = 200) => (typeof v === "string" ? v.slice(0, max) : typeof v === "number" ? String(v) : "");

export async function POST(req: Request) {
  if (!tokenValido(req, env.capturaToken())) {
    return NextResponse.json({ ok: false, erro: "nao_autorizado" }, { status: 401 });
  }
  let corpo: Record<string, unknown>;
  try {
    corpo = ((await lerCorpo(req)) ?? {}) as Record<string, unknown>;
  } catch (e) {
    const grande = e instanceof CorpoGrandeDemais;
    return NextResponse.json({ ok: false, erro: grande ? "corpo_grande_demais" : "corpo_invalido" }, { status: grande ? 413 : 400 });
  }

  const telefone = txt(corpo.telefono ?? corpo.telefone, 30).replace(/\D/g, "");
  if (telefone.length < 8) return NextResponse.json({ ok: false, erro: "telefone_invalido" }, { status: 400 });

  const acao = txt(corpo.acao, 20);
  let chamada;
  if (acao === "entrar") chamada = db().rpc("jornada_entrar", { p_telefone: telefone, p_nome: txt(corpo.nombre, 80) || null });
  else if (acao === "consultar") chamada = db().rpc("jornada_consultar", { p_telefone: telefone });
  else if (acao === "estado") chamada = db().rpc("jornada_estado", { p_telefone: telefone });
  else if (acao === "perfil")
    chamada = db().rpc("jornada_perfil", { p_telefone: telefone, p_faixa_etaria: txt(corpo.edad, 20), p_genero: txt(corpo.genero, 20) });
  else if (acao === "etapa")
    chamada = db().rpc("jornada_etapa", {
      p_telefone: telefone,
      p_aula: Number(corpo.aula) || 0,
      p_etapa: Number(corpo.etapa) || 0,
      p_valor: txt(corpo.valor, 200),
    });
  else if (acao === "extra_estado") chamada = db().rpc("jornada_extra_estado", { p_telefone: telefone, p_slug: txt(corpo.slug, 40) });
  else if (acao === "extra")
    chamada = db().rpc("jornada_extra", { p_telefone: telefone, p_slug: txt(corpo.slug, 40), p_valor: txt(corpo.valor, 200) });
  else return NextResponse.json({ ok: false, erro: "acao_invalida" }, { status: 400 });

  const { data, error } = await chamada;
  if (error) {
    console.error("[captura/jornada] erro no banco", acao, error.message);
    return NextResponse.json({ ok: false, erro: "erro_interno" }, { status: 500 });
  }
  const r = data as { ok: boolean; erro?: string; social?: unknown };
  if (r.ok && acao !== "consultar" && acao !== "extra_estado" && acao !== "extra") r.social = await socialEmCache();
  // tente_de_novo / bloqueada / fechada voltam 200: são respostas normais do jogo
  const status = r.ok ? 200 : STATUS[r.erro ?? ""] ?? 200;
  return NextResponse.json(r, { status, headers: { "Cache-Control": "no-store" } });
}
