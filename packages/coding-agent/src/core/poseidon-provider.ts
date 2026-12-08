import { type ApiKeyAuth, createProvider, type Model, type Provider } from "@earendil-works/pi-ai";
import { openAICompletionsApi } from "@earendil-works/pi-ai/api/openai-completions.lazy";

export const POSEIDON_PROVIDER_ID = "poseidon";
export const DEFAULT_POSEIDON_MODEL_ID = "Poseidon";
export const DEFAULT_POSEIDON_BASE_URL = "http://127.0.0.1:8000/v1";

function normalizeBaseUrl(value: string | undefined): string {
	const raw = (value ?? "").trim() || DEFAULT_POSEIDON_BASE_URL;
	return raw.replace(/\/+$/u, "");
}

function isLoopbackUrl(url: string): boolean {
	try {
		const parsed = new URL(url);
		return parsed.hostname === "127.0.0.1" || parsed.hostname === "localhost" || parsed.hostname === "::1";
	} catch {
		return false;
	}
}

export function createPoseidonProvider(): Provider<"openai-completions"> {
	const baseUrl = normalizeBaseUrl(process.env.POSEIDON_BASE_URL);
	const modelId = (process.env.POSEIDON_MODEL ?? "").trim() || DEFAULT_POSEIDON_MODEL_ID;

	const poseidonModel: Model<"openai-completions"> = {
		id: modelId,
		name: "Trident Poseidon",
		api: "openai-completions",
		provider: POSEIDON_PROVIDER_ID,
		baseUrl,
		reasoning: true,
		thinkingLevelMap: {
			minimal: "low",
			low: "low",
			medium: "low",
			high: "high",
			xhigh: "xhigh",
			max: "xhigh",
		},
		input: ["text"],
		cost: {
			input: 0,
			output: 0,
			cacheRead: 0,
			cacheWrite: 0,
		},
		contextWindow: 131072,
		maxTokens: 16384,
		compat: {
			supportsStore: false,
			supportsDeveloperRole: false,
			supportsReasoningEffort: true,
			supportsUsageInStreaming: true,
			maxTokensField: "max_tokens",
		},
	};

	const apiKeyAuth: ApiKeyAuth = {
		name: "Poseidon API key",
		login: async (interaction) => {
			interaction.signal.throwIfAborted();
			const key = await interaction.prompt({
				type: "secret",
				message: "Enter Poseidon API key (leave blank for local loopback proxy)",
			});
			interaction.signal.throwIfAborted();
			return { type: "api_key", key: key.trim() || "poseidon-local" };
		},
		resolve: async ({ ctx, credential, signal }) => {
			signal.throwIfAborted();
			if (credential?.key) {
				return { auth: { apiKey: credential.key }, env: credential.env, source: "stored credential" };
			}
			const envKey = await ctx.env("POSEIDON_API_KEY");
			signal.throwIfAborted();
			if (envKey) {
				return { auth: { apiKey: envKey }, source: "POSEIDON_API_KEY" };
			}
			if (isLoopbackUrl(baseUrl)) {
				return { auth: { apiKey: "poseidon-local" }, source: "loopback default" };
			}
			return undefined;
		},
	};

	return createProvider({
		id: POSEIDON_PROVIDER_ID,
		name: "Trident Poseidon",
		baseUrl,
		auth: { apiKey: apiKeyAuth },
		models: [poseidonModel],
		api: openAICompletionsApi(),
	});
}
