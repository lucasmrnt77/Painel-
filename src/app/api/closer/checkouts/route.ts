import { NextResponse } from "next/server";
import { env } from "@/lib/env";
import { db } from "@/lib/supabase";
import { tokenValido } from "@/lib/seguranca";
import { lerCorpo, CorpoGrandeDemais } from "@/lib/corpo";

/**
 * /api/closer/checkouts  (header x-api-token = CAPTURA_TOKEN)
 * Para a aba Closers do painel de pagamentos (servidor a servidor):
 *  GET  → quem fez checkout em /formacion no lançamento ativo (nome, WhatsApp, idade/gênero da inscrição, contato, nota).
 *  POST { id, seguimiento?, nota? } → grava contato ("Contactado" | "Sin respuesta" | "Descartado" | null) e/ou nota.
 */
const sem = () => NextResponse.json({ ok: false, erro: "nao_autorizado" }, { status: 401 });

export async function GET(req: Request) {
  if (!tokenValido(req, env.capturaToken())) return sem();
  const { data, error } = await db().rpc("closer_checkouts");
  if (error) {
    console.error("[closer/checkouts] lista", error.message);
    return NextResponse.json({ ok: false, erro: "erro_interno" }, { status: 500 });
  }
  return NextResponse.json({ ok: true, checkouts: data ?? [] }, { headers: { "Cache-Control": "no-store" } });
}

export async function POST(req: Request) {
  if (!tokenValido(req, env.capturaToken())) return sem();
  let corpo: Record<string, unknown>;
  try {
    corpo = ((await lerCorpo(req)) ?? {}) as Record<string, unknown>;
  } catch (e) {
    const grande = e instanceof CorpoGrandeDemais;
    return NextResponse.json({ ok: false, erro: grande ? "corpo_grande_demais" : "corpo_invalido" }, { status: grande ? 413 : 400 });
  }
  const id = Number(corpo.id);
  if (!Number.isInteger(id) || id <= 0) return NextResponse.json({ ok: false, erro: "id_invalido" }, { status: 400 });
  const mudarSeguimiento = "seguimiento" in corpo;
  const seguimiento = typeof corpo.seguimiento === "string" && corpo.seguimiento ? corpo.seguimiento : null;
  const nota = typeof corpo.nota === "string" ? corpo.nota.slice(0, 2000) : null;

  const { data, error } = await db().rpc("checkout_seguimiento", {
    p_id: id,
    p_seguimiento: seguimiento,
    p_mudar_seguimiento: mudarSeguimiento,
    p_nota: nota,
  });
  if (error) {
    console.error("[closer/checkouts] seguimiento", error.message);
    return NextResponse.json({ ok: false, erro: "erro_interno" }, { status: 500 });
  }
  const r = data as { ok: boolean; erro?: string };
  return NextResponse.json(r, { status: r.ok ? 200 : 400 });
}
