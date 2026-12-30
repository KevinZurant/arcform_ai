// Supabase Edge Function: analyze-shot
// Universal OpenAI-compatible multi-model adapter.
// Supports Qwen-VL (DashScope), DeepSeek, Gemini 2.5 Flash, OpenRouter, etc.
// Switch providers anytime via Supabase secrets—no Flutter rebuild required.
//
// Required secret:
//   AI_API_KEY       (falls back to GEMINI_API_KEY if unset)
// Optional secrets:
//   AI_BASE_URL      (default: https://generativelanguage.googleapis.com/v1beta/openai)
//   AI_MODEL         (default: gemini-3-flash-preview)
//   AI_SUPPORTS_VISION ("true" | "false"; auto-false when model matches /deepseek/i)

const CORS_HEADERS: Record<string, string> = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

interface ShotMetricsPayload {
  setPointIndex: number;
  releaseIndex: number;
  followThroughIndex: number;
  setElbowAngle: number;
  releaseExtensionAngle: number;
  kneeBendAngle?: number | null;
  torsoLeanAngle?: number | null;
  releaseTempoMs: number;
  releaseHeightRatio?: number | null;
  formScore: number;
  shotStyle: 'oneMotion' | 'twoMotion' | 'unknown';
}

interface RequestPayload {
  metrics?: ShotMetricsPayload;
  hand?: 'right' | 'left';
  languageCode?: string;
  keyframesBase64?: string[];
  archetypeMatch?: Record<string, unknown>;
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, 'Content-Type': 'application/json' },
  });
}

function stripMarkdownJsonFence(raw: string): string {
  const trimmed = raw.trim();
  const fenced = trimmed.match(/^```(?:json)?\s*([\s\S]*?)\s*```$/i);
  return fenced ? fenced[1].trim() : trimmed;
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS });
  }
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed' }, 405);
  }

  const apiKey = Deno.env.get('AI_API_KEY') ?? Deno.env.get('GEMINI_API_KEY');
  if (!apiKey) {
    return jsonResponse({ error: 'Missing AI_API_KEY (or GEMINI_API_KEY) secret' }, 500);
  }

  const rawBaseUrl =
    Deno.env.get('AI_BASE_URL') ??
    'https://generativelanguage.googleapis.com/v1beta/openai';
  const baseUrl = rawBaseUrl.trim().replace(/\/+$/, '');
  const model = (Deno.env.get('AI_MODEL') ?? 'gemini-3-flash-preview').trim();
  const visionFlag = Deno.env.get('AI_SUPPORTS_VISION')?.trim().toLowerCase();
  const supportsVision =
    visionFlag === 'true'
      ? true
      : visionFlag === 'false'
        ? false
        : !/deepseek/i.test(model);

  let payload: RequestPayload;
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: 'Invalid JSON body' }, 400);
  }

  if (!payload.metrics) {
    return jsonResponse({ error: 'Missing metrics payload' }, 400);
  }

  const lang = (payload.languageCode ?? 'en').startsWith('zh')
    ? 'Chinese (Simplified)'
    : 'English';
  const hand = payload.hand === 'left' ? 'left-handed' : 'right-handed';
  const keyframes = Array.isArray(payload.keyframesBase64)
    ? payload.keyframesBase64.filter((item) => typeof item === 'string' && item.length > 0).slice(0, 3)
    : [];

  const systemPrompt = `You are an elite NBA shooting coach analyzing a ${hand} shooter.
Respond ONLY in ${lang} with valid JSON matching this exact schema:
{
  "overallScore": number (0-100, anchored closely to metrics.formScore),
  "headline": string (concise punchy summary, max 12 words),
  "shotStyleSummary": string (e.g. "One-Motion (310 ms from set to release)"),
  "strengths": string[] (2-3 concrete observations anchored to the measured angles),
  "improvements": string[] (1-2 highest-impact mechanical fixes),
  "drills": [{ "title": string, "duration": string, "instructions": string }] (exactly 2 drills),
  "proBenchmarkNote": string (brief comparison to modern high-release ranges),
  "source": "cloud"
}

Trust the measured MediaPipe angles—never invent contradictory degree measurements.
If keyframes are attached (order: Set Point, Release, Follow-Through), inspect and comment specifically on:
- guide-hand thumb flick or early separation,
- shooting elbow stacking and wrist snap/gooseneck follow-through,
- release arc height / launch pocket clarity,
- lower-body balance and landing control.
If archetypeMatch is provided, naturally reference the closest shooting archetype style (without naming trademarked players) and explain how fixing the top unlock tip moves their shot closer to that blueprint.`;

  const archetypeSection = payload.archetypeMatch
    ? `\n\nMatched shooting archetype JSON:\n${JSON.stringify(payload.archetypeMatch, null, 2)}`
    : '';
  const metricsPrompt = `Measured biomechanics JSON:\n${JSON.stringify(payload.metrics, null, 2)}${archetypeSection}`;

  const userContent =
    supportsVision && keyframes.length > 0
      ? [
          { type: 'text', text: metricsPrompt },
          ...keyframes.map((base64Image) => ({
            type: 'image_url',
            image_url: { url: `data:image/jpeg;base64,${base64Image}` },
          })),
        ]
      : metricsPrompt;

  try {
    const upstreamRes = await fetch(`${baseUrl}/chat/completions`, {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Bearer ${apiKey}`,
      },
      body: JSON.stringify({
        model,
        temperature: 0.3,
        response_format: { type: 'json_object' },
        messages: [
          { role: 'system', content: systemPrompt },
          { role: 'user', content: userContent },
        ],
      }),
    });

    if (!upstreamRes.ok) {
      const errorText = await upstreamRes.text();
      return jsonResponse(
        {
          error: `AI upstream error (${upstreamRes.status})`,
          model,
          details: errorText.slice(0, 500),
        },
        502,
      );
    }

    const data = await upstreamRes.json();
    const rawContent: unknown = data?.choices?.[0]?.message?.content;
    const rawText =
      typeof rawContent === 'string'
        ? rawContent
        : Array.isArray(rawContent)
          ? rawContent
              .map((part) => (typeof part?.text === 'string' ? part.text : ''))
              .join('')
          : '';

    if (!rawText) {
      return jsonResponse({ error: 'Empty response from AI model', model }, 502);
    }

    const report = JSON.parse(stripMarkdownJsonFence(rawText));
    report.source = 'cloud';
    if (typeof report.overallScore !== 'number') {
      report.overallScore = payload.metrics.formScore;
    }

    return jsonResponse(report, 200);
  } catch (err) {
    return jsonResponse(
      { error: 'Failed to analyze shot', model, details: String(err) },
      500,
    );
  }
});
