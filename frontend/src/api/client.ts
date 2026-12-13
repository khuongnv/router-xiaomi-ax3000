import type { AuthTokens } from '../types';

const STORAGE_KEY = 'mirouter_v2_auth';

export class ApiError extends Error {
  status: number;
  constructor(message: string, status: number) {
    super(message);
    this.status = status;
  }
}

export function loadStoredAuth(): AuthTokens | null {
  try {
    const raw = localStorage.getItem(STORAGE_KEY);
    return raw ? (JSON.parse(raw) as AuthTokens) : null;
  } catch {
    return null;
  }
}

export function saveStoredAuth(tokens: AuthTokens | null): void {
  if (!tokens) {
    localStorage.removeItem(STORAGE_KEY);
  } else {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(tokens));
  }
}

let refreshPromise: Promise<AuthTokens | null> | null = null;

async function refreshAccessToken(): Promise<AuthTokens | null> {
  const current = loadStoredAuth();
  if (!current?.refresh_token) return null;
  if (!refreshPromise) {
    refreshPromise = (async () => {
      const resp = await fetch('/api/v1/auth/refresh', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          refresh_token: current.refresh_token,
          client_info: 'Web Admin Frontend',
        }),
      });
      if (!resp.ok) {
        saveStoredAuth(null);
        return null;
      }
      const next = (await resp.json()) as AuthTokens;
      saveStoredAuth(next);
      return next;
    })().finally(() => {
      refreshPromise = null;
    });
  }
  return refreshPromise;
}

export async function apiRequest<T>(
  path: string,
  options: RequestInit = {},
  retryAuth = true,
): Promise<T> {
  const auth = loadStoredAuth();
  const headers = new Headers(options.headers || {});
  if (auth?.access_token && !headers.has('Authorization')) {
    headers.set('Authorization', `Bearer ${auth.access_token}`);
  }
  if (options.body && !(options.body instanceof FormData) && !headers.has('Content-Type')) {
    headers.set('Content-Type', 'application/json');
  }

  const resp = await fetch(path, { ...options, headers });

  if (resp.status === 401 && retryAuth && auth?.refresh_token) {
    const refreshed = await refreshAccessToken();
    if (refreshed?.access_token) {
      return apiRequest<T>(path, options, false);
    }
    window.dispatchEvent(new CustomEvent('mirouter:unauthorized'));
  }

  let data: unknown = null;
  const text = await resp.text();
  if (text) {
    try {
      data = JSON.parse(text);
    } catch {
      data = { detail: text };
    }
  }

  if (!resp.ok) {
    const detail =
      typeof data === 'object' && data !== null && 'detail' in data
        ? String((data as { detail: unknown }).detail)
        : `HTTP ${resp.status}`;
    throw new ApiError(detail, resp.status);
  }

  return data as T;
}

export async function login(username: string, password: string): Promise<AuthTokens> {
  const tokens = await apiRequest<AuthTokens>(
    '/api/v1/auth/login',
    {
      method: 'POST',
      body: JSON.stringify({
        username,
        password,
        client_info: 'Web Admin Frontend',
      }),
    },
    false,
  );
  saveStoredAuth(tokens);
  return tokens;
}

export async function logout(): Promise<void> {
  const auth = loadStoredAuth();
  try {
    await fetch('/api/v1/auth/logout', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refresh_token: auth?.refresh_token ?? null }),
    });
  } catch {
    // ignore network errors on logout
  } finally {
    saveStoredAuth(null);
  }
}
