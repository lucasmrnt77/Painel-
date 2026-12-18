import Link from "next/link";
import { exigirLogin } from "@/lib/sessao";
import { contexto, param } from "@/lib/contexto";
import { escolherLancamento } from "@/lib/dados";
import { DIMENSOES, FILTROS, carregarAnalise, type Filtros } from "@/lib/analise";
import { numero } from "@/lib/formato";
import { Cartao, Kpi, montarHref, td } from "@/components/ui";
import { SemLancamento } from "@/components/cabecalho";
import { tradutor } from "@/lib/i18n/servidor";
import { AnaliseOp } from "@/components/analise-op";
import { SLUG_OP } from "@/lib/op-futuros";
import { grupoConfigurado } from "@/lib/grupo";

// Dimensões que respondem às decisões do dia a dia; as demais ficam em "Mais dimensões".
const PRINCIPAIS = ["pagina_captura", "variante", "anuncio", "pais", "faixa_etaria", "experiencia"];

const ROTULO_FILTRO: Record<string, string> = {
  pagina_captura: "Página de captura", perfil: "Perfil real", faixa_etaria_norm: "Faixa etária", genero_norm: "Gênero",
  pais: "País", canal: "Canal", experiencia: "Experiência", landing: "Landing",
  pagina_obrigado: "Pág. de obrigado", posicionamento: "Posicionamento", origem: "Origem",
};

export default async function Analise({ searchParams }: PageProps<"/analise">) {
  await exigirLogin();
  const sp = await searchParams;
  const t = await tradutor();
  const { resumos } = await contexto(sp, { semTestes: true });
  const lParam = param(sp, "l");
  const temOp = grupoConfigurado();
  const chip = (ativo: boolean) => `rounded-full border px-3 py-1 text-xs font-medium ${ativo ? "border-zinc-900 bg-zinc-900 text-white dark:border-zinc-100 dark:bg-zinc-100 dark:text-zinc-900" : "border-zinc-300 dark:border-zinc-700"}`;
  const chipOp = temOp ? <Link href={montarHref("/analise", { l: SLUG_OP })} className={chip(lParam === SLUG_OP)}>{t("OP Futuros — grupo gratuito")}</Link> : null;

  if (temOp && lParam === SLUG_OP) {
    const seletor = (
      <div className="flex flex-wrap gap-2">
        <Link href={montarHref("/analise", { l: "todos" })} className={chip(false)}>{t("Todos")}</Link>
        {resumos.map((r) => <Link key={r.slug} href={montarHref("/analise", { l: r.slug })} className={chip(false)}>{t(r.nome)}</Link>)}
        {chipOp}
      </div>
    );
    return <AnaliseOp sp={sp} seletor={seletor} />;
  }
  if (resumos.length === 0) return <SemLancamento />;

  const todos = lParam === "todos";
  const atual = todos ? null : escolherLancamento(resumos, lParam);
  const por = DIMENSOES[param(sp, "por") ?? ""] ? param(sp, "por")! : "pagina_captura";
  const filtros: Filtros = {};
  for (const k of [...FILTROS, "de", "ate"] as const) {
    const v = param(sp, k);
    if (v) filtros[k] = v;
  }

  const resumo = await carregarAnalise(atual?.lancamento_id ?? null, por, filtros);
  const grupos = resumo.grupos;
  const noGrupo = resumo.noGrupo;
  const maxLeads = Math.max(1, ...grupos.map((g) => g.leads));
  const estado = { l: todos ? "todos" : atual?.slug, por, ...filtros };
  const href = (extra: Record<string, string | undefined>) => montarHref("/analise", { ...estado, ...extra });
  const campo = "rounded-lg border border-zinc-300 bg-white px-2 py-1.5 text-sm dark:border-zinc-700 dark:bg-zinc-950";
  const temFiltro = Object.keys(filtros).length > 0;
  const botaoDim = (k: string) => (
    <Link key={k} href={href({ por: k })} className={`rounded-full border px-3 py-1 text-xs font-medium ${k === por ? "border-emerald-600 bg-emerald-600 text-white" : "border-zinc-300 text-zinc-700 hover:bg-zinc-100 dark:border-zinc-700 dark:text-zinc-300 dark:hover:bg-zinc-800"}`}>
      {t(DIMENSOES[k].rotulo)}
    </Link>
  );

  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h1 className="text-xl font-semibold">{t("Análise")}</h1>
          <p className="text-sm text-zinc-500">{todos ? t("Todos os lançamentos") : t(atual?.nome ?? "")} · {t("taxa de entrada no grupo por dimensão")}</p>
        </div>
        <div className="flex flex-wrap gap-2">
          <Link href={href({ l: "todos" })} className={`rounded-full border px-3 py-1 text-xs font-medium ${todos ? "border-zinc-900 bg-zinc-900 text-white dark:border-zinc-100 dark:bg-zinc-100 dark:text-zinc-900" : "border-zinc-300 dark:border-zinc-700"}`}>{t("Todos")}</Link>
          {resumos.map((r) => (
            <Link key={r.slug} href={href({ l: r.slug })} className={`rounded-full border px-3 py-1 text-xs font-medium ${!todos && atual?.slug === r.slug ? "border-zinc-900 bg-zinc-900 text-white dark:border-zinc-100 dark:bg-zinc-100 dark:text-zinc-900" : "border-zinc-300 dark:border-zinc-700"}`}>{t(r.nome)}</Link>
          ))}
          {chipOp}
        </div>
      </div>

      <details open={temFiltro} className="group rounded-xl border border-zinc-200 bg-white dark:border-zinc-800 dark:bg-zinc-900">
        <summary className="flex cursor-pointer list-none items-center gap-2 px-4 py-3 text-sm font-medium [&::-webkit-details-marker]:hidden">
          <span className="text-[10px] text-zinc-500 transition group-open:rotate-90">▶</span>
          {t("Filtros")}
          {temFiltro && <span className="rounded-full bg-emerald-500/15 px-2 py-0.5 text-xs text-emerald-400">{t("{n} ativo(s)", { n: Object.keys(filtros).length })}</span>}
        </summary>
        <form action="/analise" className="flex flex-wrap items-end gap-2 border-t border-zinc-200 p-4 dark:border-zinc-800">
          <input type="hidden" name="l" value={estado.l ?? ""} />
          <input type="hidden" name="por" value={por} />
          {FILTROS.map((k) => (
            <label key={k} className="space-y-1 text-xs text-zinc-500">
              <span className="block">{t(ROTULO_FILTRO[k])}</span>
              <select name={k} defaultValue={filtros[k] ?? ""} className={`${campo} max-w-44`}>
                <option value="">{t("Todos")}</option>
                {(resumo.opcoes[k] ?? []).slice(0, 80).map((o) => <option key={o} value={o}>{t(o)}</option>)}
              </select>
            </label>
          ))}
          <label className="space-y-1 text-xs text-zinc-500"><span className="block">{t("De")}</span><input type="date" name="de" defaultValue={filtros.de} className={campo} /></label>
          <label className="space-y-1 text-xs text-zinc-500"><span className="block">{t("Até")}</span><input type="date" name="ate" defaultValue={filtros.ate} className={campo} /></label>
          <button className="rounded-lg bg-zinc-900 px-3 py-1.5 text-sm font-medium text-white dark:bg-zinc-100 dark:text-zinc-900">{t("Filtrar")}</button>
          {temFiltro && <Link href={montarHref("/analise", { l: estado.l, por })} className="px-2 py-1.5 text-sm text-zinc-500 hover:underline">{t("limpar")}</Link>}
        </form>
      </details>

      <div className="grid grid-cols-2 gap-3 md:grid-cols-4">
        <Kpi rotulo={t("Leads (pessoas únicas)")} valor={numero(resumo.total)} detalhe={temFiltro ? t("de {n} no total", { n: numero(resumo.totalBase) }) : undefined} />
        <Kpi rotulo={t("Entraram no grupo")} valor={numero(noGrupo)} destaque="verde" />
        <Kpi rotulo={t("Taxa de entrada")} valor={resumo.total ? `${((100 * noGrupo) / resumo.total).toFixed(1)}%` : "—"} />
        <Kpi rotulo={t("Itens na tabela")} valor={numero(grupos.length)} detalhe={t(DIMENSOES[por].rotulo)} />
      </div>

      <Cartao>
        <div className="mb-3 flex flex-wrap items-start gap-2">
          {[...PRINCIPAIS, ...(PRINCIPAIS.includes(por) ? [] : [por])].map((k) => botaoDim(k))}
          <details className="group/mais w-full sm:w-auto">
            <summary className="inline-flex cursor-pointer list-none rounded-full border border-dashed border-zinc-600 px-3 py-1 text-xs font-medium text-zinc-400 hover:text-zinc-100 [&::-webkit-details-marker]:hidden">
              {t("Mais dimensões")} <span className="ml-1 transition group-open/mais:rotate-180">▾</span>
            </summary>
            <div className="mt-2 flex flex-wrap gap-2">
              {Object.keys(DIMENSOES).filter((k) => !PRINCIPAIS.includes(k) && k !== por).map((k) => botaoDim(k))}
            </div>
          </details>
        </div>
        <div className="-mx-4 overflow-x-auto">
          <table className="w-full min-w-[640px] text-left text-sm">
            <thead>
              <tr className="border-b border-zinc-200 text-xs text-zinc-500 dark:border-zinc-800">
                <th className="px-4 py-2 font-medium">{t(DIMENSOES[por].rotulo)}</th>
                <th className="px-4 py-2 font-medium text-right">Leads</th>
                <th className="px-4 py-2 font-medium">{t("% do total")}</th>
                <th className="px-4 py-2 font-medium text-right">{t("No grupo")}</th>
                <th className="px-4 py-2 font-medium text-right">{t("Taxa de entrada")}</th>
              </tr>
            </thead>
            <tbody className="divide-y divide-zinc-100 dark:divide-zinc-800">
              {grupos.slice(0, 300).map((g) => {
                const pouco = g.leads < 30;
                const corTaxa = pouco ? "text-zinc-400" : g.pct >= 90 ? "text-emerald-700 dark:text-emerald-400" : g.pct < 75 ? "text-rose-700 dark:text-rose-400" : "";
                return (
                  <tr key={g.chave} className="hover:bg-zinc-50 dark:hover:bg-zinc-800/50">
                    <td className={`${td} max-w-md break-words`}>{t(g.chave)}</td>
                    <td className={`${td} tabular text-right`}>{numero(g.leads)}</td>
                    <td className={td}>
                      <div className="flex items-center gap-2">
                        <div className="h-2 rounded-sm bg-zinc-400" style={{ width: `${Math.max(2, (100 * g.leads) / maxLeads) * 0.6}%` }} />
                        <span className="tabular text-xs text-zinc-500">{g.share.toFixed(1)}%</span>
                      </div>
                    </td>
                    <td className={`${td} tabular text-right`}>{numero(g.noGrupo)}</td>
                    <td className={`${td} tabular text-right font-medium ${corTaxa}`} title={pouco ? t("Menos de 30 leads: taxa pouco confiável") : undefined}>
                      {g.pct.toFixed(1)}%
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
          {grupos.length === 0 && <p className="px-4 py-8 text-center text-sm text-zinc-500">{t("Nenhum lead com esses filtros.")}</p>}
        </div>
        <p className="mt-3 text-xs text-zinc-500">
          {t("Cada pessoa conta uma vez por lançamento (primeira inscrição). Taxas em cinza têm menos de 30 leads. Verde ≥ 90%, vermelho < 75%.")}
        </p>
      </Cartao>
    </>
  );
}
