// mn-ai — 망남 사이트 공용 AI Edge Function (Supabase, Deno)
//
// 모드 3종:
//   review   : 사업결과보고 검수 (오탈자·비문·내용 점검 + 수정본)  → report.html
//   helpdesk : e나라도움 매뉴얼 발췌 → 자연어 답변                → helpdesk.html
//   summary  : 월간 단위사업 실적 → 종합요약                      → monthly-report.html
//
// 배포(지미):
//   supabase secrets set ANTHROPIC_API_KEY=sk-ant-...
//   supabase functions deploy mn-ai
// 호출은 로그인(JWT) + mn_members 승인 회원만 허용한다.

import Anthropic from "npm:@anthropic-ai/sdk";
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: unknown): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

const SUBPROJECT_NAMES =
  "A1. 교육문화스테이션 조성 / A2. 망남활력스테이션 조성 / A3. 어항시설 정비 / B1. 망남 건강관리실 / B2. 망남 마을학교 / B3. 생산자 주도 유통체계";

const REVIEW_SCHEMA = {
  type: "object",
  properties: {
    typos: { type: "array", items: { type: "string" }, description: "오탈자·맞춤법 지적 (원문→수정 형식)" },
    grammar: { type: "array", items: { type: "string" }, description: "비문·어색한 문장 지적" },
    issues: { type: "array", items: { type: "string" }, description: "내용상 문제점 (누락 항목, 사업명 오표기, 날짜·수치 불일치 등)" },
    fixedText: { type: "string", description: "지적사항을 반영한 전체 수정본. 고칠 것이 없으면 원문 그대로." },
  },
  required: ["typos", "grammar", "issues", "fixedText"],
  additionalProperties: false,
} as const;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json(405, { error: "POST only" });

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return json(400, { error: "잘못된 요청 형식" });
  }
  const mode = body.mode as string;

  // ── 권한 확인 ──
  // port/portdoc은 주민용 공개 페이지(port-request.html)에서 비로그인으로 쓰는 모드다.
  // 나머지(review/helpdesk/summary/promo)는 로그인 + mn_members 승인 회원만.
  const PUBLIC_MODES = ["port", "portdoc"];
  if (!PUBLIC_MODES.includes(mode)) {
    const authHeader = req.headers.get("Authorization") ?? "";
    const sb = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authHeader } } },
    );
    const { data: userData } = await sb.auth.getUser();
    const email = userData?.user?.email;
    if (!email) return json(401, { error: "로그인이 필요합니다" });
    const { data: isAdmin } = await sb.rpc("is_admin");
    if (isAdmin !== true) {
      const { data: member } = await sb.from("mn_members").select("approved").eq("email", email).maybeSingle();
      if (!member?.approved) return json(403, { error: "승인된 회원이 아닙니다" });
    }
  }

  const apiKey = Deno.env.get("ANTHROPIC_API_KEY");
  if (!apiKey) return json(503, { error: "AI 키가 아직 설정되지 않았습니다 (관리자에게 문의)" });
  const anthropic = new Anthropic({ apiKey });

  try {
    // ── ① 사업결과보고 검수 ──
    if (mode === "review") {
      const text = String(body.text ?? "").slice(0, 20000);
      if (!text.trim()) return json(400, { error: "검수할 본문이 없습니다" });
      const title = String(body.title ?? "");
      const response = await anthropic.messages.create({
        model: "claude-opus-4-8",
        max_tokens: 16000,
        thinking: { type: "adaptive" },
        output_config: { format: { type: "json_schema", schema: REVIEW_SCHEMA } },
        system:
          "너는 완도군 망남항 어촌신활력증진사업(해수부 공모, 앵커조직: 사회혁신교육원 사회적협동조합)의 사업결과보고서 검수 담당이다. " +
          "공공기관에 제출·공개되는 글이므로 격식 있는 보고체를 기준으로 본다. " +
          `단위사업 정식 명칭: ${SUBPROJECT_NAMES}. ` +
          "오탈자(typos), 비문·어색한 문장(grammar), 내용상 문제점(issues: 일시·장소·인원 등 필수 항목 누락, 사업명 오표기, 수치·날짜 불일치)을 찾고, " +
          "지적을 반영한 전체 수정본(fixedText)을 만들어라. 원문의 사실관계·수치는 임의로 바꾸지 말고 표기만 바로잡는다. " +
          "문제가 없으면 각 배열은 비우고 fixedText는 원문 그대로 반환한다.",
        messages: [{ role: "user", content: `제목: ${title}\n\n본문:\n${text}` }],
      });
      const block = response.content.find((b) => b.type === "text");
      if (!block || block.type !== "text") throw new Error("빈 응답");
      const result = JSON.parse(block.text);
      return json(200, { ready: true, ...result });
    }

    // ── ② 이나라도움 헬프데스크 답변 ──
    if (mode === "helpdesk") {
      const question = String(body.question ?? "").slice(0, 500);
      if (!question.trim()) return json(400, { error: "질문이 없습니다" });
      const excerpts = Array.isArray(body.excerpts) ? body.excerpts.slice(0, 3) : [];
      const excerptText = excerpts
        .map((e: { t?: string; p?: number; c?: string }, i: number) =>
          `[발췌 ${i + 1}] ${e.t ?? ""} (매뉴얼 ${e.p ?? "?"}쪽)\n${String(e.c ?? "").slice(0, 2000)}`)
        .join("\n\n");
      const response = await anthropic.messages.create({
        model: "claude-opus-4-8",
        max_tokens: 4096,
        thinking: { type: "adaptive" },
        system:
          "너는 보조사업자(사회혁신교육원 직원)를 돕는 e나라도움 사용법 안내 담당이다. " +
          "아래에 제공되는 '기획재정부 e나라도움 보조사업자 매뉴얼' 발췌만을 근거로, 담당 직원이 바로 따라 할 수 있게 단계별로 쉽게 설명하라. " +
          "발췌에 없는 내용은 지어내지 말고 '매뉴얼에서 확인되지 않으니 완도군 담당 부서나 e나라도움 콜센터(1670-9595)에 확인하라'고 안내한다. " +
          "답변 끝에 근거 쪽수를 밝힌다. 존댓말, 400자 안팎.",
        messages: [{
          role: "user",
          content: excerptText
            ? `질문: ${question}\n\n매뉴얼 발췌:\n${excerptText}`
            : `질문: ${question}\n\n(매뉴얼에서 관련 발췌를 찾지 못함 — 일반적인 안내와 확인 경로만 제시할 것)`,
        }],
      });
      const block = response.content.find((b) => b.type === "text");
      return json(200, { ready: true, answer: block && block.type === "text" ? block.text : "" });
    }

    // ── ③ 월간보고 종합요약 ──
    if (mode === "summary") {
      const year = Number(body.year), month = Number(body.month);
      const subs = Array.isArray(body.subprojects) ? body.subprojects : [];
      if (!subs.length) return json(400, { error: "요약할 실적이 없습니다" });
      const source = subs
        .map((s: { name?: string; status?: string; content?: Record<string, string> }) => {
          const c = s.content ?? {};
          return `■ ${s.name}${s.status !== "final" ? " (임시저장분)" : ""}\n` +
            `- 추진 내용: ${c.work ?? "-"}\n- 실적: ${c.results ?? "-"}\n- 예산: ${c.budget ?? "-"}\n- 다음 달 계획: ${c.plan ?? "-"}\n- 특이사항: ${c.notes ?? "-"}`;
        })
        .join("\n\n")
        .slice(0, 30000);
      const response = await anthropic.messages.create({
        model: "claude-opus-4-8",
        max_tokens: 4096,
        thinking: { type: "adaptive" },
        system:
          "너는 완도군 망남항 어촌신활력증진사업 앵커조직(사회혁신교육원 사회적협동조합)의 월간보고서 작성 담당이다. " +
          "단위사업별 실적 기록을 바탕으로 완도군에 제출할 월간보고서의 '종합 요약'을 작성하라. " +
          "구성: ①이달의 핵심 성과 2~4개(정량 수치는 기록에 있는 그대로 인용) ②전반적 추진 상황 한 단락 ③주요 애로·건의 사항(있을 때만). " +
          "기록에 없는 수치나 사실을 지어내지 않는다. 격식 있는 보고체(~함, ~임), 600자 안팎, 마크다운 없이 일반 문장과 '- ' 목록만 사용.",
        messages: [{ role: "user", content: `${year}년 ${month}월 단위사업별 실적 기록:\n\n${source}` }],
      });
      const block = response.content.find((b) => b.type === "text");
      return json(200, { ready: true, summary: block && block.type === "text" ? block.text : "" });
    }

    // ── ④ 홍보 문안 (인스타 캡션 + 카드뉴스 문구) ──
    if (mode === "promo") {
      const text = String(body.text ?? "").slice(0, 15000);
      const title = String(body.title ?? "");
      if (!text.trim()) return json(400, { error: "원문이 없습니다" });
      const PROMO_SCHEMA = {
        type: "object",
        properties: {
          caption: { type: "string", description: "인스타그램 게시글 캡션 (본문 + 줄바꿈 + 해시태그 8~12개)" },
          cards: {
            type: "array",
            description: "카드뉴스 4~6장. 1장은 표지(짧고 강한 제목), 마지막 장은 참여·문의 안내",
            items: {
              type: "object",
              properties: {
                head: { type: "string", description: "카드 상단 큰 글씨 (15자 안팎)" },
                body: { type: "string", description: "카드 본문 (2~3줄, 60자 안팎)" },
              },
              required: ["head", "body"],
              additionalProperties: false,
            },
          },
        },
        required: ["caption", "cards"],
        additionalProperties: false,
      } as const;
      const response = await anthropic.messages.create({
        model: "claude-opus-4-8",
        max_tokens: 8000,
        thinking: { type: "adaptive" },
        output_config: { format: { type: "json_schema", schema: PROMO_SCHEMA } },
        system:
          "너는 완도군 망남항 어촌신활력증진사업의 SNS 홍보 담당이다. 사업결과보고서를 주민·군민이 보는 인스타그램 콘텐츠로 바꾼다. " +
          "말투는 따뜻하고 쉬운 구어체(어르신도 이해), 이모지 적당히, 과장·확정되지 않은 사실 금지 — 보고서에 있는 내용만 쓴다. " +
          "해시태그에 #망남항 #어촌신활력증진사업 #완도 를 반드시 포함한다. " +
          "카드뉴스는 사진 위에 얹을 짧은 문구이므로 길면 안 된다.",
        messages: [{ role: "user", content: `보고서 제목: ${title}\n\n보고서 본문:\n${text}` }],
      });
      const block = response.content.find((b) => b.type === "text");
      if (!block || block.type !== "text") throw new Error("빈 응답");
      return json(200, { ready: true, ...JSON.parse(block.text) });
    }

    // ── ⑤ 어항시설 개선 — 주민 맞춤 안내 (공개) ──
    if (mode === "port") {
      const want = String(body.want ?? "").slice(0, 1500);
      if (!want.trim()) return json(400, { error: "요청 내용이 없습니다" });
      const category = String(body.category ?? "").slice(0, 60);
      const loc = String(body.location ?? "").slice(0, 120);
      const policies = Array.isArray(body.policies) ? body.policies.slice(0, 4) : [];
      const polText = policies
        .map((p: { name?: string; host?: string; support?: string; how?: string; note?: string }, i: number) =>
          `[사업 ${i + 1}] ${p.name} (주관: ${p.host})\n지원: ${p.support}\n신청: ${p.how}${p.note ? `\n유의: ${p.note}` : ""}`)
        .join("\n\n").slice(0, 8000);
      const response = await anthropic.messages.create({
        model: "claude-opus-4-8",
        max_tokens: 2048,
        thinking: { type: "adaptive" },
        system:
          "너는 완도군 망남항 어촌신활력증진사업 앵커조직의 주민 안내 담당이다. 어르신도 이해할 수 있는 쉬운 존댓말로 답한다. " +
          "아래 '지원사업 목록'에 있는 내용만 근거로, 주민의 요청에 가장 맞는 사업 1~2개를 골라 ①왜 이 사업이 맞는지 ②다음에 무엇을 하면 되는지(이 페이지에서 신청서 작성·접수하면 앵커조직이 검토·전달한다는 점 포함)를 안내하라. " +
          "목록에 없는 조건·금액·기한은 절대 지어내지 말고 '접수 후 담당자가 확인해 알려드린다'고 말한다. 500자 안팎, 마크다운 없이.",
        messages: [{
          role: "user",
          content: `주민 요청 — 시설 종류: ${category}${loc ? `, 위치: ${loc}` : ""}\n내용: ${want}\n\n지원사업 목록:\n${polText || "(매칭된 사업 없음 — 접수하면 담당자가 직접 찾아 안내한다고 알려줄 것)"}`,
        }],
      });
      const block = response.content.find((b) => b.type === "text");
      return json(200, { ready: true, guide: block && block.type === "text" ? block.text : "" });
    }

    // ── ⑥ 어항시설 개선 — 신청서 문안 다듬기 (공개) ──
    if (mode === "portdoc") {
      const state = String(body.state ?? "").slice(0, 3000);
      const request = String(body.request ?? "").slice(0, 3000);
      if (!state.trim() || !request.trim()) return json(400, { error: "다듬을 내용이 없습니다" });
      const effect = String(body.effect ?? "").slice(0, 1500);
      const category = String(body.category ?? "").slice(0, 60);
      const loc = String(body.location ?? "").slice(0, 120);
      const PORTDOC_SCHEMA = {
        type: "object",
        properties: {
          state: { type: "string", description: "현황 및 문제점 — 격식 있는 건의문체로 다듬은 것" },
          request: { type: "string", description: "개선 요청 내용 — 격식 있는 건의문체로 다듬은 것" },
          effect: { type: "string", description: "기대 효과 — 없으면 현황·요청에서 자연스럽게 도출해 2~3문장 작성" },
        },
        required: ["state", "request", "effect"],
        additionalProperties: false,
      } as const;
      const response = await anthropic.messages.create({
        model: "claude-opus-4-8",
        max_tokens: 4096,
        thinking: { type: "adaptive" },
        output_config: { format: { type: "json_schema", schema: PORTDOC_SCHEMA } },
        system:
          "너는 주민이 행정기관에 내는 시설 개선 건의서 문안을 다듬는 담당이다. " +
          "주민이 구어체로 쓴 내용을 격식 있는 건의문체(~함, ~하고자 함 또는 정중한 경어체)로 다듬되, " +
          "주민이 말하지 않은 사실·수치·지명을 추가하지 말고, 뜻이 바뀌지 않게 하라. 안전 위험이 언급되면 그 점을 앞세워 강조해도 된다. " +
          "기대 효과가 비어 있으면 현황·요청 내용에서 자연스럽게 도출되는 효과만 2~3문장으로 쓴다.",
        messages: [{
          role: "user",
          content: `시설 종류: ${category}${loc ? `, 위치: ${loc}` : ""}\n\n[현황 및 문제점]\n${state}\n\n[개선 요청 내용]\n${request}\n\n[기대 효과]\n${effect || "(비어 있음)"}`,
        }],
      });
      const block = response.content.find((b) => b.type === "text");
      if (!block || block.type !== "text") throw new Error("빈 응답");
      return json(200, { ready: true, ...JSON.parse(block.text) });
    }

    return json(400, { error: `알 수 없는 mode: ${mode}` });
  } catch (e) {
    console.error("mn-ai error:", e);
    return json(500, { error: "AI 처리 중 오류가 발생했습니다" });
  }
});
