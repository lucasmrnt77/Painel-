/**
 * Etapas do funil que NÃO vêm do banco deste painel, informadas à mão:
 * - clase1: pessoas ativas na primeira live (Clase 1), segundo a equipe;
 * - compradores e faturação líquida (US$): do painel de pagamentos (pessoas, não transações).
 * Atualize aqui quando os números mudarem (ex.: señas cobradas) e ajuste `atualizadoEm`.
 */
export type ResultadoInformado = { clase1: number; compradores: number; faturacaoUsd: number; atualizadoEm: string };

export const RESULTADOS: Record<string, ResultadoInformado> = {
  "setembro-26": { clase1: 4459, compradores: 373, faturacaoUsd: 285131, atualizadoEm: "18/12/2026" },
  "dez-26": { clase1: 1825, compradores: 101, faturacaoUsd: 72051, atualizadoEm: "18/12/2026" },
};
