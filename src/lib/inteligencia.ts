import "server-only";
import { db } from "./supabase";
import { listarResumos, type Resumo } from "./dados";
import { RESULTADOS } from "./resultados-lancamento";
import { emCache } from "./cache";

/**
 * Inteligência (18/12/2026): dados do dashboard executivo da Base de leads.
 * Regras de cada número estão em REGRAS (mostradas na tela).
 */

export type Edicao = {
  edicao_id: number; codigo: string; nome: string; inicio: string; lancamento_id: number | null;
  leads: number; compradores_et: number; compradores_tpp: number; compras_et_sem_valor: number; investimento: number | null;
};

export type LinhaLancamento = {
  codigo: string; nome: string; inicio: string;
  leads: number; compradores: number; fonteCompradores: "pagamentos" | "base";
  conversao: number | null;            // compradores ÷ leads (%)
  investimento: number | null;
  custoComprador: number | null;       // investimento ÷ compradores
  faturamento: number | null;          // só quando confiável (painel de pagamentos)
  ticket: number | null; receitaLead: number | null; roas: number | null;
  slug: string | null;
};

export type Etapa = { rotulo: string; atual: number | null; anterior: number | null; taxaAtual: number | null; taxaAnterior: number | null; perdaUsd: number | null };

export type Oportunidade = { titulo: string; problema: string; evidencia: string; impactoUsd: number | null; impacto: string; acao: string; prioridade: "Alta" | "Média" | "Baixa"; confianca: string; esforco: string };

const div = (a: number | null | undefined, b: number | null | undefined) => (a != null && b ? a / b : null);

async function carregarInteligenciaAoVivo() {
  const [eds, resumos, ck] = await Promise.all([
    db().from("v_bd_inteligencia_edicao").select("*").order("inicio"),
    listarResumos(),
    db().from("v_bd_inteligencia_checkout").select("*"),
  ]);
  if (eds.error) throw new Error(eds.error.message);
  const porId = new Map<number, Resumo>(resumos.map((r) => [r.lancamento_id, r]));

  const linhas: LinhaLancamento[] = ((eds.data ?? []) as Edicao[])
    .filter((e) => e.compradores_et > 0 || (e.lancamento_id && RESULTADOS[porId.get(e.lancamento_id)?.slug ?? ""]))
    .map((e) => {
      const r = e.lancamento_id ? porId.get(e.lancamento_id) : undefined;
      const x = r ? RESULTADOS[r.slug] : undefined;
      const compradores = x?.compradores ?? e.compradores_et;
      const inv = e.investimento != null ? Number(e.investimento) : null;
      const fat = x?.faturacaoUsd ?? null;
      return {
        codigo: e.codigo, nome: e.nome, inicio: e.inicio, leads: e.leads, compradores,
        fonteCompradores: x ? "pagamentos" : "base",
        conversao: div(compradores * 100, e.leads), investimento: inv, custoComprador: div(inv, compradores),
        faturamento: fat, ticket: div(fat, compradores), receitaLead: div(fat, e.leads), roas: div(fat, inv),
        slug: r?.slug ?? null,
      } satisfies LinhaLancamento;
    });

  const atual = linhas.at(-1) ?? null;
  const anterior = linhas.length > 1 ? linhas.at(-2)! : null;

  // Funil do lançamento atual × anterior (só lançamentos do painel têm grupo e Clase 1)
  const ra = atual?.slug ? resumos.find((r) => r.slug === atual.slug) : undefined;
  const rb = anterior?.slug ? resumos.find((r) => r.slug === anterior.slug) : undefined;
  const xa = ra ? RESULTADOS[ra.slug] : undefined;
  const xb = rb ? RESULTADOS[rb.slug] : undefined;
  const ticket = atual?.ticket ?? null;
  let funil: Etapa[] = [];
  if (ra && xa) {
    const va = [ra.inscritos, ra.no_grupo, xa.clase1, xa.compradores];
    const vb = rb && xb ? [rb.inscritos, rb.no_grupo, xb.clase1, xb.compradores] : null;
    const rot = ["Inscritos (formulário)", "Entraram no grupo", "Assistiram à Clase 1", "Compradores"];
    funil = va.map((v, i) => {
      const ta = i ? div(v * 100, va[i - 1]) : null;
      const tb = i && vb ? div(vb[i] * 100, vb[i - 1]) : null;
      // Perda em US$: compradores a mais se esta etapa tivesse a taxa do anterior (as demais etapas iguais às de hoje)
      let perda: number | null = null;
      if (i && ta != null && tb != null && tb > ta && ticket) {
        let extra = va[i - 1] * (tb - ta) / 100;
        for (let k = i + 1; k < va.length; k++) extra *= va[k] / va[k - 1];
        perda = extra * ticket;
      }
      return { rotulo: rot[i], atual: v, anterior: vb ? vb[i] : null, taxaAtual: ta, taxaAnterior: tb, perdaUsd: perda };
    });
  }

  const checkout = ((ck.data ?? []) as { lancamento_id: number; checkouts: number; compraram: number }[]).find((c) => c.lancamento_id === ra?.lancamento_id) ?? null;

  // ── Oportunidades (no máximo 3, ordenadas pelo impacto em US$) ──
  const ops: Oportunidade[] = [];
  const fmt = (v: number) => `US$ ${Math.round(v).toLocaleString("pt-BR")}`;
  const p1 = (v: number | null) => (v == null ? "—" : `${v.toFixed(1).replace(".", ",")}%`);
  const pior = funil.filter((e) => e.perdaUsd).sort((a, b) => b.perdaUsd! - a.perdaUsd!)[0];
  if (pior && anterior && atual) {
    ops.push({
      titulo: `Etapa “${pior.rotulo}”`,
      problema: `É a etapa do funil que mais custou faturamento em ${atual.nome} comparado com ${anterior.nome}.`,
      evidencia: `Passagem para esta etapa: ${p1(pior.taxaAtual)} agora × ${p1(pior.taxaAnterior)} em ${anterior.nome}.`,
      impactoUsd: pior.perdaUsd, impacto: `≈ ${fmt(pior.perdaUsd!)} a mais se a taxa voltasse ao nível de ${anterior.nome} (estimativa: as outras etapas e o ticket médio ficam como hoje).`,
      acao: pior.rotulo === "Assistiram à Clase 1"
        ? "Blindar os grupos antes da Clase 1 (plano de contenção de grupos, números de reserva) e reforçar o lembrete da aula por WhatsApp e e-mail no dia, 1 h e 10 min antes."
        : pior.rotulo === "Compradores"
          ? "Rever a oferta e o fechamento da Clase 1 (bônus com prazo, prova social, closers chamando quem assistiu e não comprou nas primeiras 24 h)."
          : "Rever o caminho página → grupo (redirecionamento, link do grupo e mensagem de boas-vindas).",
      prioridade: "Alta", confianca: "Alta: números reais dos dois lançamentos", esforco: "Médio",
    });
  }
  const antes = linhas.slice(0, -1).filter((l) => l.custoComprador != null);
  if (atual?.custoComprador != null && antes.length) {
    const media = antes.reduce((s, l) => s + l.custoComprador!, 0) / antes.length;
    const melhor = antes.reduce((a, b) => (a.custoComprador! < b.custoComprador! ? a : b));
    if (atual.custoComprador > media) {
      const excesso = (atual.custoComprador - media) * atual.compradores;
      ops.push({
        titulo: "Custo por comprador",
        problema: `Cada comprador custou ${fmt(atual.custoComprador)} em anúncios, acima da média dos lançamentos anteriores.`,
        evidencia: `Média anterior ${fmt(media)} · melhor: ${melhor.nome} com ${fmt(melhor.custoComprador!)}.`,
        impactoUsd: excesso, impacto: `≈ ${fmt(excesso)} gastos acima da média para o mesmo número de compradores.`,
        acao: `Na aba Anúncios, cortar os anúncios com custo por lead qualificado acima do previsto e repetir os públicos e criativos de ${melhor.nome}.`,
        prioridade: excesso > 20000 ? "Alta" : "Média", confianca: "Alta: investimento e compradores registrados", esforco: "Baixo",
      });
    }
  }
  if (checkout && ticket) {
    const abandonos = checkout.checkouts - checkout.compraram;
    const potencial = abandonos * ticket * 0.1;
    ops.push({
      titulo: "Carrinhos abandonados",
      problema: `${abandonos} pessoas começaram o checkout e não compraram.`,
      evidencia: `${checkout.checkouts} checkouts iniciados, ${checkout.compraram} compraram (${p1(div(checkout.compraram * 100, checkout.checkouts))}).`,
      impactoUsd: potencial, impacto: `≈ ${fmt(potencial)} se 10% deles fecharem (premissa) com o ticket médio de hoje.`,
      acao: "Contato do closer em até 30 min após o abandono e um disparo final com prazo (último dia da oferta) só para essa lista.",
      prioridade: "Média", confianca: "Média: o impacto usa uma premissa de 10%", esforco: "Baixo",
    });
  }
  ops.sort((a, b) => (b.impactoUsd ?? 0) - (a.impactoUsd ?? 0));

  return { linhas, atual, anterior, funil, checkout, oportunidades: ops.slice(0, 3), nomeAnterior: rb?.nome ?? null };
}

export const REGRAS: [string, string][] = [
  ["Leads", "Pessoas únicas (telefone normalizado) inscritas no lançamento, segundo a Base de leads."],
  ["Compradores", "Pessoas únicas do Expert Trader (pago completo, seña ou esperando pago). Em set e dez/2026, o número do painel de pagamentos; nos anteriores, o da Base de leads."],
  ["Conversão", "Compradores ÷ leads do mesmo lançamento."],
  ["Faturamento", "Faturação líquida (sem devoluções) do painel de pagamentos. Nos lançamentos antigos falta o valor de muitas compras, então aparece “—”."],
  ["Ticket médio / Receita por lead", "Faturamento ÷ compradores / Faturamento ÷ leads."],
  ["Investimento / Custo por comprador / ROAS", "Soma do gasto na Meta do lançamento; investimento ÷ compradores; faturamento ÷ investimento. Lucro não aparece: não há custos além dos anúncios."],
  ["Funil", "Inscritos e grupo: Painel Sendflow. Clase 1, compradores e faturação: informados em src/lib/resultados-lancamento.ts."],
];

export const FALTAM: [string, string][] = [
  ["Faturamento dos lançamentos até mai/2026", "Valor de cada compra (muitas sem valor na Base de leads)."],
  ["País em out/2025, dez/2025, set/2026 e dez/2026", "Próxima fase: deduzir pelo código do telefone (598 = Uruguai, 54 = Argentina)."],
  ["Origem e campanha antes de set/2026", "UTM do lead (só existe a partir de set/2026)."],
  ["Clase 1 e checkout antes de dez/2026", "Assistentes da Clase 1 e checkouts iniciados não eram registrados."],
  ["Pós-venda (acesso, suporte, retenção)", "Data de liberação do acesso, entrada no grupo de alunos, chamados de suporte e uso da plataforma."],
  ["TPP de dez/2026", "As compras do TPP de dezembro ainda não estão na Base de leads."],
];

// Leituras pesadas com cache curto (ver lib/cache.ts).
export const carregarInteligencia = emCache("inteligencia.carregarInteligencia", carregarInteligenciaAoVivo, 300);
