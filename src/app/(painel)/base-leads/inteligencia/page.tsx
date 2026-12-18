import { exigirLogin } from "@/lib/sessao";
import { carregarInteligencia, FALTAM, REGRAS, type LinhaLancamento } from "@/lib/inteligencia";
import { numero } from "@/lib/formato";
import { Cartao, Kpi } from "@/components/ui";
import { tradutor } from "@/lib/i18n/servidor";

export const dynamic = "force-dynamic";

const usd = (v: number | null | undefined) => (v == null ? "—" : `US$ ${Math.round(v).toLocaleString("pt-BR")}`);
const usd2 = (v: number | null | undefined) => (v == null ? "—" : `US$ ${v.toLocaleString("pt-BR", { minimumFractionDigits: 2, maximumFractionDigits: 2 })}`);
const pct = (v: number | null | undefined, casas = 1) => (v == null ? "—" : `${v.toFixed(casas).replace(".", ",")}%`);
/** Variação em % de b para a (positiva = subiu). */
const varia = (a: number | null | undefined, b: number | null | undefined) => (a != null && b ? ((a - b) / b) * 100 : null);

function Delta({ v, inverter = false }: { v: number | null; inverter?: boolean }) {
  if (v == null) return null;
  const bom = inverter ? v < 0 : v > 0;
  return <span className={`tabular text-xs font-semibold ${bom ? "text-emerald-400" : "text-rose-400"}`}>{v > 0 ? "▲" : "▼"} {pct(Math.abs(v), 0)}</span>;
}

/**
 * Inteligência (18/12/2026): o dashboard executivo da Base de leads.
 * Cinco perguntas: quanto faturamos, onde perdemos, o que mudou entre lançamentos,
 * o que fazer primeiro e o que ainda não dá para medir.
 */
export default async function Inteligencia() {
  await exigirLogin();
  const t = await tradutor();
  const { linhas, atual, anterior, funil, checkout, oportunidades } = await carregarInteligencia();
  if (!atual) return <p className="text-sm text-zinc-500">{t("Ainda não há lançamentos com compras na Base de leads.")}</p>;
  const ant = anterior ?? ({} as Partial<LinhaLancamento>);
  const maxConv = Math.max(...linhas.map((l) => l.conversao ?? 0), 0.01);
  const maxCusto = Math.max(...linhas.map((l) => l.custoComprador ?? 0), 1);

  return (
    <>
      <div>
        <h1 className="text-xl font-semibold">{t("Inteligência")}</h1>
        <p className="text-sm text-zinc-500">
          {t("{a} comparado com {b} · o que mudou, onde perdemos e o que fazer primeiro.", { a: atual.nome, b: anterior?.nome ?? "—" })}
        </p>
      </div>

      {/* 1 · Linha executiva: só o que decide */}
      <section className="grid grid-cols-2 gap-3 lg:grid-cols-4">
        <Kpi rotulo={t("Faturamento líquido")} valor={usd(atual.faturamento)} destaque="verde"
          detalhe={anterior ? `${t("antes")} ${usd(ant.faturamento)}` : undefined} />
        <Kpi rotulo={t("Compradores")} valor={numero(atual.compradores)} destaque="verde"
          detalhe={anterior ? `${t("antes")} ${numero(ant.compradores)}` : undefined} />
        <Kpi rotulo={t("Conversão lead → comprador")} valor={pct(atual.conversao, 2)}
          destaque={atual.conversao != null && ant.conversao != null && atual.conversao < ant.conversao ? "vermelho" : "verde"}
          detalhe={anterior ? `${t("antes")} ${pct(ant.conversao, 2)}` : undefined} />
        <Kpi rotulo={t("Custo por comprador")} valor={usd(atual.custoComprador)}
          destaque={atual.custoComprador != null && ant.custoComprador != null && atual.custoComprador > ant.custoComprador ? "vermelho" : "verde"}
          detalhe={anterior ? `${t("antes")} ${usd(ant.custoComprador)}` : undefined} />
      </section>
      <section className="grid grid-cols-3 gap-3">
        {[
          { r: "Ticket médio", a: atual.ticket, b: ant.ticket, f: usd },
          { r: "Receita por lead", a: atual.receitaLead, b: ant.receitaLead, f: usd2 },
          { r: "ROAS (faturamento ÷ anúncios)", a: atual.roas, b: ant.roas, f: (v: number | null | undefined) => (v == null ? "—" : `${v.toFixed(2).replace(".", ",")}×`) },
        ].map((k) => (
          <div key={k.r} className="rounded-xl border border-zinc-800 bg-zinc-900 px-4 py-3">
            <div className="text-xs text-zinc-500">{t(k.r)}</div>
            <div className="mt-0.5 flex flex-wrap items-baseline gap-x-2">
              <span className="tabular text-lg font-semibold">{k.f(k.a)}</span>
              <Delta v={varia(k.a, k.b)} />
            </div>
          </div>
        ))}
      </section>

      {/* 2 · Oportunidades: no máximo 3, pela ordem do impacto em US$ */}
      {oportunidades.length > 0 && (
        <Cartao titulo={t("Oportunidades de melhoria")}>
          <ol className="space-y-4">
            {oportunidades.map((o, i) => (
              <li key={o.titulo} className="grid gap-1.5 sm:grid-cols-[2rem_1fr]">
                <span className="grid h-7 w-7 place-items-center rounded-full bg-emerald-500/15 text-sm font-semibold text-emerald-400">{i + 1}</span>
                <div className="space-y-1 text-sm">
                  <div className="flex flex-wrap items-center gap-2">
                    <strong className="text-zinc-100">{o.titulo}</strong>
                    <span className={`rounded-full px-2 py-0.5 text-[11px] font-semibold ${o.prioridade === "Alta" ? "bg-rose-500/15 text-rose-400" : "bg-amber-500/15 text-amber-400"}`}>{t("Prioridade {p}", { p: o.prioridade })}</span>
                    {o.impactoUsd != null && <span className="tabular text-sm font-semibold text-emerald-400">≈ {usd(o.impactoUsd)}</span>}
                  </div>
                  <p className="text-zinc-300">{o.problema}</p>
                  <p className="text-zinc-500"><span className="text-zinc-400">{t("Evidência:")}</span> {o.evidencia}</p>
                  <p className="text-zinc-500"><span className="text-zinc-400">{t("Impacto:")}</span> {o.impacto}</p>
                  <p className="text-zinc-200"><span className="text-emerald-400">{t("Ação:")}</span> {o.acao}</p>
                  <p className="text-xs text-zinc-500">{t("Confiança:")} {o.confianca} · {t("Esforço:")} {o.esforco}</p>
                </div>
              </li>
            ))}
          </ol>
        </Cartao>
      )}

      {/* 3 · Funil do lançamento atual × anterior */}
      {funil.length > 0 && (
        <Cartao titulo={t("Funil · {a} × {b}", { a: atual.nome, b: anterior?.nome ?? "—" })}>
          <ol className="divide-y divide-zinc-800">
            {funil.map((e) => {
              const maior = e.perdaUsd != null && e.perdaUsd === Math.max(...funil.map((x) => x.perdaUsd ?? 0));
              return (
                <li key={e.rotulo} className={`grid grid-cols-[1fr_auto] items-center gap-x-3 gap-y-0.5 py-2.5 sm:grid-cols-[1fr_6rem_8rem_8rem_9rem] ${maior ? "-mx-4 bg-rose-500/5 px-4" : ""}`}>
                  <span className="text-sm text-zinc-300">{t(e.rotulo)}</span>
                  <span className="tabular text-right font-semibold">{e.atual == null ? "—" : numero(e.atual)}</span>
                  <span className={`tabular text-xs sm:text-right sm:text-sm ${maior ? "font-semibold text-rose-400" : "text-zinc-400"}`}>{e.taxaAtual != null ? t("{p} passam", { p: pct(e.taxaAtual) }) : ""}</span>
                  <span className="tabular text-right text-xs text-zinc-500">{e.anterior != null ? `${numero(e.anterior)}${e.taxaAnterior != null ? ` · ${pct(e.taxaAnterior)}` : ""}` : ""}</span>
                  <span className="tabular text-right text-xs font-semibold text-rose-400 sm:text-sm">{e.perdaUsd ? `− ${usd(e.perdaUsd)}` : ""}</span>
                </li>
              );
            })}
          </ol>
          {checkout && (
            <p className="mt-3 border-t border-zinc-800 pt-3 text-sm text-zinc-400">
              {t("Checkout iniciado:")} <b className="tabular text-zinc-100">{numero(checkout.checkouts)}</b> · {t("compraram")} <b className="tabular text-emerald-400">{numero(checkout.compraram)}</b> · {t("abandonaram")} <b className="tabular text-amber-400">{numero(checkout.checkouts - checkout.compraram)}</b>
            </p>
          )}
          <p className="mt-2 text-xs text-zinc-500">{t("Em vermelho, quanto cada etapa custou em faturamento comparado com o lançamento anterior (estimativa: compradores a mais se a taxa fosse a de antes × ticket médio de hoje).")}</p>
        </Cartao>
      )}

      {/* 4 · Evolução por lançamento */}
      <Cartao titulo={t("Lançamento a lançamento")}>
        <div className="-mx-4 overflow-x-auto">
          <table className="w-full min-w-[720px] text-left text-sm">
            <thead>
              <tr className="border-b border-zinc-800 text-xs text-zinc-500">
                {["Lançamento", "Leads", "Compradores", "Conversão", "Investimento", "Custo por comprador", "Faturamento", "ROAS"].map((h, i) => (
                  <th key={h} className={`px-4 py-2 font-medium ${i ? "text-right" : ""}`}>{t(h)}</th>
                ))}
              </tr>
            </thead>
            <tbody className="divide-y divide-zinc-800">
              {linhas.map((l) => (
                <tr key={l.codigo} className={l === atual ? "bg-emerald-500/5" : ""}>
                  <td className="px-4 py-2.5 font-medium">{t(l.nome)}</td>
                  <td className="tabular px-4 py-2.5 text-right">{numero(l.leads)}</td>
                  <td className="tabular px-4 py-2.5 text-right font-semibold text-emerald-400" title={l.fonteCompradores === "pagamentos" ? t("Painel de pagamentos") : t("Base de leads")}>{numero(l.compradores)}</td>
                  <td className="px-4 py-2.5">
                    <div className="flex items-center justify-end gap-2">
                      <div className="hidden h-1.5 w-16 rounded-full bg-zinc-800 sm:block"><div className="h-full rounded-full bg-emerald-500" style={{ width: `${((l.conversao ?? 0) / maxConv) * 100}%` }} /></div>
                      <span className="tabular w-12 text-right">{pct(l.conversao, 2)}</span>
                    </div>
                  </td>
                  <td className="tabular px-4 py-2.5 text-right text-zinc-400">{usd(l.investimento)}</td>
                  <td className="px-4 py-2.5">
                    <div className="flex items-center justify-end gap-2">
                      {l.custoComprador != null && <div className="hidden h-1.5 w-16 rounded-full bg-zinc-800 sm:block"><div className="h-full rounded-full bg-amber-500" style={{ width: `${(l.custoComprador / maxCusto) * 100}%` }} /></div>}
                      <span className="tabular w-16 text-right">{usd(l.custoComprador)}</span>
                    </div>
                  </td>
                  <td className="tabular px-4 py-2.5 text-right font-semibold text-emerald-400">{usd(l.faturamento)}</td>
                  <td className="tabular px-4 py-2.5 text-right">{l.roas == null ? "—" : `${l.roas.toFixed(2).replace(".", ",")}×`}</td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        <p className="mt-3 text-xs text-zinc-500">{t("Verde: conversão (quanto maior, melhor). Âmbar: custo por comprador (quanto menor, melhor). “—” = dado não registrado ou não confiável.")}</p>
      </Cartao>

      {/* 5 · Transparência: como se calcula e o que falta medir */}
      <details className="rounded-xl border border-zinc-800 bg-zinc-900 px-4 py-3">
        <summary className="cursor-pointer text-sm font-semibold">{t("Como cada número é calculado e o que ainda falta medir")}</summary>
        <div className="mt-3 grid gap-4 text-sm md:grid-cols-2">
          <dl className="space-y-2">
            {REGRAS.map(([k, v]) => (<div key={k}><dt className="font-medium text-zinc-200">{t(k)}</dt><dd className="text-zinc-500">{t(v)}</dd></div>))}
          </dl>
          <dl className="space-y-2">
            {FALTAM.map(([k, v]) => (<div key={k}><dt className="font-medium text-amber-400">{t(k)}</dt><dd className="text-zinc-500">{t("Falta:")} {t(v)}</dd></div>))}
          </dl>
        </div>
      </details>
    </>
  );
}
