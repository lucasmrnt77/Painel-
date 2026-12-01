import { NextResponse } from "next/server";
import { env } from "@/lib/env";
import { db } from "@/lib/supabase";
import { tokenValido } from "@/lib/seguranca";
import { lerCorpo, CorpoGrandeDemais } from "@/lib/corpo";

/**
 * POST /api/captura/checkout  (header x-api-token = CAPTURA_TOKEN)
 * Checkout da página /formacion (General): quem clicou em "¡ACCEDER A LA FORMACIÓN!".
 * Chamado só pelo servidor da página. Corpo: { telefono, nombre?, origem: "popup" | "jornada" | "automatico" }
 */
const txt = (v: unknown, max = 200) => (typeof v === "string" ? v.slice(0, max) : "");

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
  const telefone = txt(corpo.telefono, 30).replace(/\D/g, "");
  if (telefone.length < 10) return NextResponse.json({ ok: false, erro: "telefone_invalido" }, { status: 400 });

  const { data, error } = await db().rpc("checkout_registrar", {
    p_telefone: telefone,
    p_nome: txt(corpo.nombre, 80) || null,
    p_origem: txt(corpo.origem, 20) || "popup",
  });
  if (error) {
    console.error("[captura/checkout] erro no banco", error.message);
    return NextResponse.json({ ok: false, erro: "erro_interno" }, { status: 500 });
  }
  const r = data as { ok: boolean; erro?: string };
  return NextResponse.json(r, { status: r.ok ? 200 : 400, headers: { "Cache-Control": "no-store" } });
}
