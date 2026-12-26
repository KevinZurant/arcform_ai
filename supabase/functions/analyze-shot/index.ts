// Supabase Edge Function: analyze-shot
// Proxies basketball shooting keyframes + MediaPipe geometry JSON to Gemini 2.5 Flash
// so API keys are NEVER shipped inside the Flutter client.
//
// Deploy:
//   supabase secrets set GEMINI_API_KEY=your_key_here
//   supabase functions deploy analyze-shot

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
  formScore: number;
  shotStyle: 'oneMotion' | 'twoMotion' | 'unknown';
}

interface RequestPayload {
  metrics?: ShotMetricsPayload;
  hand?: 'right' | 'left';
  languageCode?: string;
  keyframesBase64?: string[];
}

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS_HEADERS, 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === 'OPTIONS') {
    return new Response('ok', { headers: CORS_HEADERS });
  }
  if (req.method !== 'POST') {
    return jsonResponse({ error: 'Method not allowed' }, 405);
  }

  const apiKey = Deno.env.get('GEMINI_API_KEY');
  if (!apiKey) {
    return jsonResponse({ error: 'Missing GEMINI_API_KEY secret' }, 500);
  }

  let payload: RequestPayload;
  try {
    payload = await req.json();
  } catch {
    return jsonResponse({ error: 'Invalid JSON body' }, 400);
  }

  if (!payload.metrics) {
    return jsonResponse({ error: 'Missing metrics payload' }, 400);
  }

  const lang = (payload.languageCode ?? 'en').startsWith('zh') ? 'Chinese (Simplified)' : 'English';
  const hand = payload.hand === 'left' ? 'left-handed' : 'right-handed';
  const keyframes = Array.isArray(payload.keyframesBase64)
    ? payload.keyframesBase64.slice(0, 3)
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
  "source": "gemini"
}

Trust the measured MediaPipe angles below—never invent contradictory degree measurements.
If keyframes are attached (order: Set Point, Release, Follow-Through), also mention visible wrist snap, balance, or guide-hand habits.`;

  const parts: Array<Record<string, unknown>> = [
    { text: systemPrompt },
    { text: `Measured biomechanics JSON:\n${JSON.stringify(payload.metrics, null, 2)}` },
  ];

  for (const base64Image of keyframes) {
    if (typeof base64Image === 'string' && base64Image.length > 0) {
      parts.push({
        inlineData: {
          mimeType: 'image/jpeg',
          data: base64Image,
        },
      });
    }
  }

  const geminiUrl =
    `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${encodeURIComponent(apiKey)}`;

  try {
    const geminiRes = await fetch(geminiUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({
        contents: [{ role: 'user', parts }],
        generationConfig: {
          temperature: 0.3,
          responseMimeType: 'application/json',
        },
      }),
    });

    if (!geminiRes.ok) {
      const errorText = await geminiRes.text();
      return jsonResponse(
        { error: `Gemini upstream error (${geminiRes.status})`, details: errorText.slice(0, 500) },
        502,
      );
    }

    const data = await geminiRes.json();
    const rawText: string | undefined =
      data?.candidates?.[0]?.content?.parts?.[0]?.text;

    if (!rawText) {
      return jsonResponse({ error: 'Empty response from Gemini' }, 502);
    }

    const report = JSON.parse(rawText);
    report.source = 'gemini';
    if (typeof report.overallScore !== 'number') {
      report.overallScore = payload.metrics.formScore;
    }

    return jsonResponse(report, 200);
  } catch (err) {
    return jsonResponse(
      { error: 'Failed to analyze shot', details: String(err) },
      500,
    );
  }
});
