import { contexto, param, type Busca as Sp } from "@/lib/contexto";
import { POR_PAGINA } from "@/lib/dados";
import { dataHora, faixaBonita, generoBonito, linkWhatsapp, numero } from "@/lib/formato";
import { Busca, Cartao, Chips, Kpi, Paginacao, Tabela, montarHref, td } from "@/components/ui";
import { CabecalhoPagina, SemLancamento } from "@/components/cabecalho";
import { tradutor } from "@/lib/i18n/servidor";
import { paisDoTelefone } from "@/lib/inscritos";
import { listarJornada, MINIMOS_JORNADA, resumoJornada, type FiltroJornada } from "@/lib/jornada-painel";

const corChances = (n: number) =>
  n >= 9 ? "text-emerald-600 dark:text-emerald-400" : n >= 6 ? "text-amber-600 dark:text-amber-400" : "text-zinc-500";

/**
 * Jornada (sorteo): cada jogador da página /jornada com as chances no total e por aula.
 * Serve para separar os leads mais engajados e exportar para disparos pela API.
 * Filtros: ?min= (chances mínimas) ?ins=sim|nao ?q= (nome ou telefone) ?p=
 */
export default async function Jornada({ searchParams }: { searchParams: Promise<Sp> }) {
  const sp = await searchParams;
  const t = await tradutor();
  const { resumos, atual } = await contexto(sp, { semTestes: true });
  if (!atual) return (<><CabecalhoPagina titulo={t("Jornada (sorteo)")} resumos={resumos} atual={null} /><SemLancamento /></>);

  const minN = Number(param(sp, "min"));
  const min = (MINIMOS_JORNADA as readonly number[]).includes(minN) ? minN : undefined;
  const insP = param(sp, "ins");
  const inscrito = insP === "sim" || insP === "nao" ? insP : undefined;
  const q = param(sp, "q");
  const p = Number(param(sp, "p") ?? 1) || 1;
  const filtro: FiltroJornada = { min, inscrito, q };

  const [resumo, lista] = await Promise.all([
    resumoJornada(atual.lancamento_id),
    listarJornada(atual.lancamento_id, filtro, p, POR_PAGINA),
  ]);

  const estado = { l: atual.slug, min, ins: inscrito, q };
  const href = (extra: Record<string, string | number | undefined>) => montarHref("/jornada", { ...estado, p: undefined, ...extra });
  const exportar = montarHref("/api/exportar/jornada", { l: atual.slug, min, ins: inscrito, q });
  const pct = (a: number, b: number) => (b ? `${((100 * a) / b).toFixed(1)}%` : "—");

  return (
    <>
      <CabecalhoPagina titulo={t("Jornada (sorteo)")} resumos={resumos} atual={atual} subtitulo={t("Chances de cada jogador da página /jornada")} />

      <section className="grid grid-cols-2 gap-3 md:grid-cols-5">
        <Kpi rotulo={t("Jogadores")} valor={numero(resumo.total)} detalhe={t("{n} inscritos no lançamento", { n: numero(resumo.inscritos) })} />
        <Kpi rotulo={t("Média de chances")} valor={resumo.media.toFixed(1)} detalhe={t("de 12 possíveis")} />
        <Kpi rotulo={t("6+ chances")} valor={numero(resumo.porMinimo[6])} detalhe={pct(resumo.porMinimo[6], resumo.total)} />
        <Kpi rotulo={t("9+ chances")} valor={numero(resumo.porMinimo[9])} detalhe={pct(resumo.porMinimo[9], resumo.total)} destaque="verde" />
        <Kpi rotulo={t("12 de 12")} valor={numero(resumo.porMinimo[12])} detalhe={pct(resumo.porMinimo[12], resumo.total)} destaque="verde" />
      </section>

      <Cartao>
        <div className="space-y-3">
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-xs text-zinc-500">{t("Chances")}</span>
            <Chips
              ativo={min ? String(min) : "todos"}
              itens={[
                { valor: "todos", rotulo: t("Todos"), qtd: resumo.total, href: href({ min: undefined }) },
                ...MINIMOS_JORNADA.map((n) => ({ valor: String(n), rotulo: n === 12 ? "12" : `${n}+`, qtd: resumo.porMinimo[n], href: href({ min: n }) })),
              ]}
            />
          </div>
          <div className="flex flex-wrap items-center gap-2">
            <span className="text-xs text-zinc-500">{t("Inscrito no lançamento")}</span>
            <Chips
              ativo={inscrito ?? "todos"}
              itens={[
                { valor: "todos", rotulo: t("Todos"), href: href({ ins: undefined }) },
                { valor: "sim", rotulo: t("Sim"), href: href({ ins: "sim" }) },
                { valor: "nao", rotulo: t("Não"), href: href({ ins: "nao" }) },
              ]}
            />
          </div>
          <div className="flex flex-wrap items-end justify-between gap-3 border-t border-zinc-200 pt-3 dark:border-zinc-800">
            <Busca acao="/jornada" valor={q} ocultos={{ l: atual.slug, min: min ? String(min) : undefined, ins: inscrito }} placeholder={t("Nome ou telefone")} />
            <a href={exportar} className="rounded-lg bg-emerald-600 px-3 py-1.5 text-sm font-medium text-white hover:bg-emerald-500">
              {t("Exportar CSV ({n})", { n: numero(lista.total) })}
            </a>
          </div>
          <p className="text-xs text-zinc-500">{t("Ordenado por chances (maior primeiro). O CSV sai com os mesmos filtros. Datas no horário do Uruguai.")}</p>
        </div>
      </Cartao>

      <Cartao titulo={t("Jogadores ({n})", { n: numero(lista.total) })}>
        <Tabela
          cabecalho={["#", t("Nome"), "WhatsApp", t("País"), t("Chances"), t("Aula 1"), t("Aula 2"), t("Aula 3"), t("Aula 4"), t("Inscrito"), t("E-mail"), t("Idade"), t("Gênero"), t("Entrou em"), t("Última etapa")]}
          vazio={lista.linhas.length === 0}
        >
          {lista.linhas.map((j, i) => (
            <tr key={j.telefone} className="hover:bg-zinc-50 dark:hover:bg-zinc-800/50">
              <td className={`${td} tabular text-zinc-500`}>{(p - 1) * POR_PAGINA + i + 1}</td>
              <td className={`${td} whitespace-nowrap font-medium`}>{j.nome ?? "—"}</td>
              <td className={`${td} tabular whitespace-nowrap`}>
                {linkWhatsapp(j.telefone) ? <a className="hover:underline" href={linkWhatsapp(j.telefone)!} target="_blank" rel="noreferrer">{j.telefone}</a> : j.telefone}
              </td>
              <td className={`${td} whitespace-nowrap`}>{t(paisDoTelefone(j.telefone))}</td>
              <td className={`${td} tabular whitespace-nowrap text-right font-semibold ${corChances(j.chances)}`}>{j.chances}/12</td>
              {[j.c1, j.c2, j.c3, j.c4].map((c, k) => (
                <td key={k} className={`${td} tabular text-right ${c === 3 ? "text-emerald-600 dark:text-emerald-400" : "text-zinc-500"}`}>{c}/3</td>
              ))}
              <td className={`${td} whitespace-nowrap`}>{j.inscrito ? t("Sim") : t("Não")}</td>
              <td className={`${td} whitespace-nowrap text-xs text-zinc-500`}>{j.email ?? "—"}</td>
              <td className={`${td} whitespace-nowrap text-zinc-600 dark:text-zinc-400`}>{t(faixaBonita(j.faixa_etaria))}</td>
              <td className={`${td} whitespace-nowrap text-zinc-600 dark:text-zinc-400`}>{t(generoBonito(j.genero))}</td>
              <td className={`${td} tabular whitespace-nowrap text-zinc-500`}>{dataHora(j.criado_em)}</td>
              <td className={`${td} tabular whitespace-nowrap text-zinc-500`}>{dataHora(j.ultima_etapa_em)}</td>
            </tr>
          ))}
        </Tabela>
        <div className="mt-4">
          <Paginacao pagina={lista.pagina} total={lista.total} porPagina={POR_PAGINA} href={(n) => montarHref("/jornada", { ...estado, p: n })} />
        </div>
      </Cartao>
    </>
  );
}
