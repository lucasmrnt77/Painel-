import { numero } from "@/lib/formato";
import { tradutor } from "@/lib/i18n/servidor";
import { RESULTADOS } from "@/lib/resultados-lancamento";
import type { Resumo } from "@/lib/dados";

type Etapa = { rotulo: string; valor: number | null; base: number | null };

function etapas(r: Resumo): Etapa[] {
  const x = RESULTADOS[r.slug];
  return [
    { rotulo: "Leads", valor: r.inscritos, base: null },
    { rotulo: "Entraram no grupo", valor: r.no_grupo, base: r.inscritos },
    { rotulo: "Assistiram à Clase 1", valor: x?.clase1 ?? null, base: r.no_grupo },
    { rotulo: "Compradores", valor: x?.compradores ?? null, base: x?.clase1 ?? null },
  ];
}

const taxa = (v: number | null, b: number | null) => (v != null && b ? (100 * v) / b : null);
const pct = (v: number | null) => (v == null ? "—" : `${v.toFixed(1).replace(".", ",")}%`);
const usd = (v: number) => `US$ ${numero(Math.round(v))}`;

/**
 * Funil completo do lançamento (lead → grupo → Clase 1 → comprador → faturação),
 * lado a lado com o lançamento anterior. A etapa que mais caiu fica em vermelho.
 */
export async function FunilLancamento({ atual, anterior }: { atual: Resumo; anterior: Resumo | null }) {
  const t = await tradutor();
  const xa = RESULTADOS[atual.slug];
  const xb = anterior ? RESULTADOS[anterior.slug] : undefined;
  const ea = etapas(atual);
  const eb = anterior ? etapas(anterior) : null;

  // Etapa com a maior queda relativa da taxa de passagem
  let pior = -1, piorQueda = 0;
  ea.forEach((e, i) => {
    const ta = taxa(e.valor, e.base), tb = eb ? taxa(eb[i].valor, eb[i].base) : null;
    if (ta != null && tb) { const q = (ta - tb) / tb; if (q < piorQueda) { piorQueda = q; pior = i; } }
  });

  const porLead = (x: typeof xa | undefined, r: Resumo | null) => (x && r?.inscritos ? x.faturacaoUsd / r.inscritos : null);
  const fa = porLead(xa, atual), fb = porLead(xb, anterior);

  return (
    <section className="rounded-xl border border-zinc-800 bg-zinc-900">
      <header className="flex flex-wrap items-baseline justify-between gap-2 border-b border-zinc-800 px-4 py-3">
        <h2 className="text-sm font-semibold">{t("Funil do lançamento")}</h2>
        {anterior && <span className="text-xs text-zinc-500">{t("comparado com {n}", { n: t(anterior.nome) })}</span>}
      </header>
      <ol className="divide-y divide-zinc-800">
        {ea.map((e, i) => {
          const ta = taxa(e.valor, e.base);
          const b = eb?.[i];
          const tb = b ? taxa(b.valor, b.base) : null;
          const ruim = i === pior;
          return (
            <li key={e.rotulo} className={`grid grid-cols-[1fr_auto] items-center gap-x-3 gap-y-0.5 px-4 py-2.5 sm:grid-cols-[1fr_7rem_6rem_9rem] ${ruim ? "bg-rose-500/5" : ""}`}>
              <span className="text-sm text-zinc-300">{t(e.rotulo)}</span>
              <span className="tabular text-right text-base font-semibold">{e.valor == null ? "—" : numero(e.valor)}</span>
              <span className={`tabular text-xs sm:text-right sm:text-sm ${ruim ? "font-semibold text-rose-400" : "text-zinc-400"}`}>
                {e.base == null ? "" : t("{p} da etapa anterior", { p: pct(ta) })}
              </span>
              <span className="tabular text-right text-xs text-zinc-500">
                {b && b.valor != null ? (e.base == null ? numero(b.valor) : `${numero(b.valor)} · ${pct(tb)}`) : ""}
              </span>
            </li>
          );
        })}
        <li className="grid grid-cols-[1fr_auto] items-center gap-x-3 gap-y-0.5 px-4 py-2.5 sm:grid-cols-[1fr_7rem_6rem_9rem]">
          <span className="text-sm text-zinc-300">{t("Faturação líquida")}</span>
          <span className="tabular text-right text-base font-semibold text-emerald-400">{xa ? usd(xa.faturacaoUsd) : "—"}</span>
          <span className="tabular text-xs text-zinc-400 sm:text-right sm:text-sm">{fa != null ? t("{v} por lead", { v: `US$ ${fa.toFixed(2).replace(".", ",")}` }) : ""}</span>
          <span className="tabular text-right text-xs text-zinc-500">{xb ? `${usd(xb.faturacaoUsd)}${fb != null ? ` · US$ ${fb.toFixed(2).replace(".", ",")}` : ""}` : ""}</span>
        </li>
      </ol>
      <p className="border-t border-zinc-800 px-4 py-2 text-[11px] text-zinc-500">
        {xa
          ? t("Clase 1, compradores e faturação são informados à mão (atualizado em {d}). Em vermelho: a etapa que mais caiu em relação ao lançamento anterior.", { d: xa.atualizadoEm })
          : t("Clase 1, compradores e faturação ainda não informados para este lançamento.")}
      </p>
    </section>
  );
}
