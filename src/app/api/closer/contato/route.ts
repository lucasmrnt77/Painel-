import { NextResponse } from "next/server";
import { env } from "@/lib/env";
import { db } from "@/lib/supabase";
import { tokenValido } from "@/lib/seguranca";

/**
 * /api/closer/contato?tel=<WhatsApp completo>  (header x-api-token = CAPTURA_TOKEN)
 * Servidor a servidor, para o formulário de pagamento sugerir nome e email pelo WhatsApp.
 * Procura pelos últimos 8 dígitos e só aceita se o número completo também bater (evita confundir países):
 * nome do checkout da /formacion ou do login da jornada; email da inscrição do evento.
 * Devolve os dados completos só para o servidor do painel de pagamentos, que mostra mascarado ao navegador.
 * `perfil` (10/12/2026): gênero, idade, experiência e página da captura, para a busca de lead do suporte.
 */
const sem = () => NextResponse.json({ ok: false, erro: "nao_autorizado" }, { status: 401 });

const digitos = (t: unknown) => String(t ?? "").replace(/\D/g, "");
const mesmoNumero = (a: unknown, b: string) => {
  const x = digitos(a);
  return !!x && (x === b || x.endsWith(b) || b.endsWith(x)) && Math.min(x.length, b.length) >= 8;
};

export async function GET(req: Request) {
  if (!tokenValido(req, env.capturaToken())) return sem();
  const tel = digitos(new URL(req.url).searchParams.get("tel"));
  if (tel.length < 8 || tel.length > 15) return NextResponse.json({ ok: false, erro: "tel_invalido" }, { status: 400 });
  const chave = tel.slice(-8);

  const [ins, chk, jog] = await Promise.all([
    db().from("inscricoes").select("nome, email, telefone, criado_em, faixa_etaria, genero, experiencia, pagina_captura, pagina").eq("telefone_chave", chave).order("criado_em", { ascending: false }).limit(5),
    db().from("checkout_iniciados").select("nome, telefone, ultimo_em").eq("telefone_chave", chave).order("ultimo_em", { ascending: false }).limit(5),
    db().from("jornada_jogadores").select("nome, telefone, ultimo_acesso_em, faixa_etaria, genero").eq("telefone_chave", chave).order("ultimo_acesso_em", { ascending: false }).limit(5),
  ]);
  if (ins.error || chk.error || jog.error) {
    console.error("[closer/contato]", ins.error?.message ?? chk.error?.message ?? jog.error?.message);
    return NextResponse.json({ ok: false, erro: "erro_interno" }, { status: 500 });
  }
  type L = { nome?: string | null; email?: string | null; telefone?: string | null; criado_em?: string | null;
    faixa_etaria?: string | null; genero?: string | null; experiencia?: string | null; pagina_captura?: string | null; pagina?: string | null };
  const doNumero = (l: L[] | null) => (l ?? []).filter(x => mesmoNumero(x.telefone, tel));
  const i = doNumero(ins.data as L[]), c = doNumero(chk.data as L[]), j = doNumero(jog.data as L[]);
  const nome = [...c, ...j, ...i].map(x => x.nome?.trim()).find(n => n && n.length >= 2) ?? null;
  const email = [...i].map(x => x.email?.trim().toLowerCase()).find(e => e && e.includes("@")) ?? null;
  const primeiro = (k: keyof L, ...listas: L[][]) => listas.flat().map(x => (x[k] ?? "").toString().trim()).find(Boolean) || null;
  const perfil = {
    genero: primeiro("genero", i, j),
    faixa_etaria: primeiro("faixa_etaria", i, j),
    experiencia: primeiro("experiencia", i),
    pagina: primeiro("pagina_captura", i) ?? primeiro("pagina", i),
    inscrito_em: i[0]?.criado_em ?? null,
  };
  return NextResponse.json({ ok: true, nome, email, perfil }, { headers: { "Cache-Control": "no-store" } });
}
