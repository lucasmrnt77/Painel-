"use client";

import Link from "next/link";
import { useState, useTransition } from "react";
import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useIdioma, useT } from "@/lib/i18n/cliente";
import { IDIOMAS } from "@/lib/i18n";
import { trocarIdioma } from "@/lib/i18n/acoes";

type Item = { href: string; rotulo: string; icone: keyof typeof ICONES; externo?: boolean };
type Grupo = { titulo?: string; itens: Item[]; recolhido?: boolean };

// Uso diário em cima; configuração e o que está parado ficam recolhidos (abrem sozinhos se a página atual estiver dentro).
const MENU: Grupo[] = [
  {
    itens: [
      { href: "/", rotulo: "Visão geral", icone: "inicio" },
      { href: "/base-leads/inteligencia", rotulo: "Inteligência", icone: "grafico" },
      { href: "/alertas", rotulo: "Alertas", icone: "sino" },
    ],
  },
  {
    titulo: "Lançamento",
    itens: [
      { href: "/inscritos", rotulo: "Inscritos", icone: "pessoas" },
      { href: "/analise", rotulo: "Análise", icone: "grafico" },
      { href: "/anuncios", rotulo: "Anúncios", icone: "tendencia" },
      { href: "/recuperacao", rotulo: "Recuperação", icone: "chat" },
    ],
  },
  {
    titulo: "Configuração",
    recolhido: true,
    itens: [
      { href: "/paginas", rotulo: "Páginas", icone: "camadas" },
      { href: "/links", rotulo: "Links", icone: "link" },
      { href: "/linhas", rotulo: "Linhas telefônicas", icone: "chat" },
      { href: "/eventos", rotulo: "Sendflow e importação", icone: "camadas" },
      { href: "/lancamentos", rotulo: "Lançamentos", icone: "calendario" },
      { href: "/base-leads", rotulo: "Base de leads", icone: "pessoas" },
      { href: "/base-leads/tpp", rotulo: "TPP → Expert Trader", icone: "tendencia" },
      { href: "/meta", rotulo: "Saúde na Meta", icone: "pulso" },
    ],
  },
  {
    titulo: "Arquivo",
    recolhido: true,
    itens: [
      { href: "/jornada", rotulo: "Jornada (sorteo)", icone: "tendencia" },
      { href: "/grupo", rotulo: "Grupo gratuito", icone: "chat" },
      { href: "/redirecionador", rotulo: "Redirecionador", icone: "setas" },
    ],
  },
  {
    titulo: "Outros painéis",
    itens: [
      { href: "/trafego", rotulo: "Tráfego", icone: "tendencia", externo: true },
      { href: "/admin", rotulo: "Pagamentos", icone: "cartao", externo: true },
    ],
  },
];

// "Inscritos x grupo" virou aba dentro de Inscritos: continua marcando Inscritos no menu.
const ALIAS: Record<string, string> = { "/inscricoes": "/inscritos" };

/* Ícones de traço simples (24×24), herdam a cor do texto */
const ICONES = {
  inicio: <path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6h-6v6H4a1 1 0 0 1-1-1z" />,
  pessoas: <><circle cx="9" cy="8" r="3.5" /><path d="M2.5 20c.6-3.4 3.3-5.5 6.5-5.5s5.9 2.1 6.5 5.5" /><path d="M16 4.6a3.5 3.5 0 0 1 0 6.8M18 14.8c2 .7 3.2 2.5 3.5 5.2" /></>,
  grafico: <><path d="M4 20V10M10 20V4M16 20v-7M22 20H2" /></>,
  chat: <><path d="M4 18.5 5.3 15A8 8 0 1 1 9 19z" /></>,
  setas: <><path d="M4 7h13l-3-3M20 17H7l3 3" /></>,
  link: <><path d="M10 14a4.5 4.5 0 0 0 6.4 0l3-3a4.5 4.5 0 0 0-6.4-6.4l-1 1" /><path d="M14 10a4.5 4.5 0 0 0-6.4 0l-3 3a4.5 4.5 0 0 0 6.4 6.4l1-1" /></>,
  camadas: <><path d="m12 3 9 5-9 5-9-5z" /><path d="m3 13 9 5 9-5" /></>,
  calendario: <><rect x="3.5" y="5" width="17" height="15.5" rx="2" /><path d="M3.5 10h17M8 3v4M16 3v4" /></>,
  tendencia: <><path d="m3 17 6-6 4 4 8-8" /><path d="M15 7h6v6" /></>,
  cartao: <><rect x="2.5" y="5" width="19" height="14" rx="2" /><path d="M2.5 10h19M6.5 15h4" /></>,
  pulso: <path d="M3 12h4l2.5-6 4 12 2.5-6H21" />,
  sino: <><path d="M6 9a6 6 0 0 1 12 0c0 6 2.5 7.5 2.5 7.5h-17S6 15 6 9" /><path d="M10 20a2 2 0 0 0 4 0" /></>,
  menu: <path d="M4 7h16M4 12h16M4 17h16" />,
  fechar: <path d="M6 6l12 12M18 6 6 18" />,
};

function Icone({ nome, className = "h-4 w-4" }: { nome: keyof typeof ICONES; className?: string }) {
  return (
    <svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={1.8} strokeLinecap="round" strokeLinejoin="round" className={className} aria-hidden>
      {ICONES[nome]}
    </svg>
  );
}

function Marca() {
  return (
    <div className="flex items-center gap-2.5">
      <span className="grid h-8 w-8 place-items-center rounded-lg bg-emerald-500/15 ring-1 ring-emerald-500/40">
        <span className="h-2.5 w-2.5 rounded-full bg-emerald-500 shadow-[0_0_10px_2px_rgba(0,208,132,0.55)]" />
      </span>
      <div className="leading-tight">
        <div className="text-sm font-semibold tracking-tight text-zinc-100">Painel Sendflow</div>
        <div className="text-[11px] text-zinc-500">Trader de Elite</div>
      </div>
    </div>
  );
}

/** Botão PT | ES: grava o idioma num cookie e recarrega o painel já traduzido. */
export function SeletorIdioma() {
  const idioma = useIdioma();
  const t = useT();
  const router = useRouter();
  const [carregando, iniciar] = useTransition();
  return (
    <div role="group" aria-label={t("Idioma")} className={`inline-flex rounded-lg border border-zinc-700 p-0.5 text-xs ${carregando ? "opacity-60" : ""}`}>
      {IDIOMAS.map((i) => (
        <button
          key={i.valor}
          type="button"
          title={i.rotulo}
          aria-pressed={idioma === i.valor}
          disabled={carregando}
          onClick={() => idioma !== i.valor && iniciar(async () => { await trocarIdioma(i.valor); router.refresh(); })}
          className={`rounded-md px-2.5 py-1 font-medium transition ${
            idioma === i.valor ? "bg-emerald-500/15 text-emerald-400 ring-1 ring-inset ring-emerald-500/30" : "text-zinc-400 hover:text-zinc-100"
          }`}
        >
          {i.curto}
        </button>
      ))}
    </div>
  );
}

function ListaMenu({ aoNavegar, avisos = {} }: { aoNavegar?: () => void; avisos?: Record<string, number> }) {
  const t = useT();
  const caminho = usePathname();
  const l = useSearchParams().get("l");
  return (
    <nav className="space-y-5" aria-label={t("Menu do painel")}>
      {MENU.map((g, i) => {
        const estaAtiva = (href: string) => {
          const c = Object.entries(ALIAS).find(([de]) => caminho.startsWith(de))?.[1] ?? caminho;
          return href === "/" || href === "/base-leads" ? c === href : c.startsWith(href);
        };
        const lista = (
          <ul className="space-y-0.5">
            {g.itens.map((it) => {
              const ativa = estaAtiva(it.href);
              const classe = `group flex items-center gap-2.5 rounded-lg px-3 py-2 text-sm transition ${
                ativa
                  ? "bg-emerald-500/10 font-medium text-emerald-400 ring-1 ring-inset ring-emerald-500/25"
                  : "text-zinc-400 hover:bg-zinc-800/70 hover:text-zinc-100"
              }`;
              const conteudo = (
                <>
                  <Icone nome={it.icone} className={`h-4 w-4 shrink-0 ${ativa ? "text-emerald-400" : "text-zinc-500 group-hover:text-zinc-300"}`} />
                  <span className="truncate">{t(it.rotulo)}</span>
                  {!!avisos[it.href] && (
                    <span className="ml-auto grid h-5 min-w-5 place-items-center rounded-full bg-rose-500 px-1.5 text-[11px] font-semibold text-white" aria-label={t("{n} problema(s)", { n: avisos[it.href] })}>
                      {avisos[it.href]}
                    </span>
                  )}
                  {it.externo && <span className="ml-auto text-[10px] text-zinc-600 group-hover:text-zinc-400">↗</span>}
                </>
              );
              return (
                <li key={it.href}>
                  {it.externo ? (
                    // Outros projetos (rewrite em next.config.ts): <a> simples, não <Link>
                    <a href={it.href} className={classe} onClick={aoNavegar}>{conteudo}</a>
                  ) : (
                    <Link href={l ? `${it.href}?l=${encodeURIComponent(l)}` : it.href} className={classe} onClick={aoNavegar} aria-current={ativa ? "page" : undefined}>
                      {conteudo}
                    </Link>
                  )}
                </li>
              );
            })}
          </ul>
        );
        const titulo = g.titulo && <span className="text-[11px] font-medium uppercase tracking-wider text-zinc-500">{t(g.titulo)}</span>;
        if (g.recolhido) {
          const aberto = g.itens.some((it) => estaAtiva(it.href));
          const nAvisos = g.itens.reduce((a, it) => a + (avisos[it.href] ?? 0), 0);
          return (
            <details key={i} open={aberto} className="group/sec">
              <summary className="mb-1.5 flex cursor-pointer list-none items-center gap-1.5 px-3 hover:text-zinc-300 [&::-webkit-details-marker]:hidden">
                <span className="text-[10px] text-zinc-600 transition group-open/sec:rotate-90">▶</span>
                {titulo}
                {nAvisos > 0 && <span className="ml-auto h-2 w-2 rounded-full bg-rose-500" aria-label={t("{n} problema(s)", { n: nAvisos })} />}
              </summary>
              {lista}
            </details>
          );
        }
        return (
          <div key={i}>
            {titulo && <div className="mb-1.5 px-3">{titulo}</div>}
            {lista}
          </div>
        );
      })}
    </nav>
  );
}

/** Menu lateral fixo no computador; no celular, barra no topo com o menu em gaveta. */
export function MenuLateral({ sair, avisos }: { sair: React.ReactNode; avisos?: Record<string, number> }) {
  const [aberto, setAberto] = useState(false);
  const t = useT();
  return (
    <>
      {/* Computador */}
      <aside className="fixed inset-y-0 left-0 z-30 hidden w-64 flex-col border-r border-zinc-800 bg-zinc-950 lg:flex">
        <div className="px-5 pb-4 pt-5"><Marca /></div>
        <div className="flex-1 overflow-y-auto px-3 pb-4">
          <ListaMenu avisos={avisos} />
        </div>
        <div className="flex items-center justify-between gap-2 border-t border-zinc-800 px-5 py-3"><div className="min-w-0 flex-1">{sair}</div><SeletorIdioma /></div>
      </aside>

      {/* Celular */}
      <header className="sticky top-0 z-30 flex items-center justify-between border-b border-zinc-800 bg-zinc-950/95 px-4 py-3 backdrop-blur lg:hidden">
        <Marca />
        <div className="flex items-center gap-2">
        <SeletorIdioma />
        <button type="button" onClick={() => setAberto(true)} aria-label={t("Abrir menu")} className="relative rounded-lg p-2 text-zinc-300 hover:bg-zinc-800">
          <Icone nome="menu" className="h-5 w-5" />
          {Object.values(avisos ?? {}).some(Boolean) && <span className="absolute right-1 top-1 h-2.5 w-2.5 rounded-full bg-rose-500" />}
        </button>
        </div>
      </header>
      {aberto && (
        <div className="fixed inset-0 z-40 lg:hidden">
          <button type="button" aria-label={t("Fechar menu")} className="absolute inset-0 bg-black/60" onClick={() => setAberto(false)} />
          <aside className="absolute inset-y-0 left-0 flex w-72 max-w-[85vw] flex-col border-r border-zinc-800 bg-zinc-950">
            <div className="flex items-center justify-between px-5 pb-4 pt-5">
              <Marca />
              <button type="button" onClick={() => setAberto(false)} aria-label={t("Fechar menu")} className="rounded-lg p-2 text-zinc-400 hover:bg-zinc-800">
                <Icone nome="fechar" className="h-5 w-5" />
              </button>
            </div>
            <div className="flex-1 overflow-y-auto px-3 pb-4">
              <ListaMenu aoNavegar={() => setAberto(false)} avisos={avisos} />
            </div>
            <div className="flex items-center justify-between gap-2 border-t border-zinc-800 px-5 py-3"><div className="min-w-0 flex-1">{sair}</div><SeletorIdioma /></div>
          </aside>
        </div>
      )}
    </>
  );
}

export function SeletorLancamento({ opcoes, atual }: { opcoes: { slug: string; nome: string; ativo: boolean }[]; atual: string | null }) {
  const router = useRouter();
  const caminho = usePathname();
  const t = useT();
  if (opcoes.length === 0) return null;
  return (
    <select
      aria-label={t("Lançamento")}
      value={atual ?? ""}
      onChange={(e) => router.push(`${caminho}?l=${encodeURIComponent(e.target.value)}`)}
      className="max-w-[60vw] rounded-lg border border-zinc-300 bg-white px-2 py-1.5 text-sm dark:border-zinc-700 dark:bg-zinc-950"
    >
      {opcoes.map((o) => (
        <option key={o.slug} value={o.slug}>
          {t(o.nome)}{o.ativo ? ` · ${t("ativo")}` : ""}
        </option>
      ))}
    </select>
  );
}
