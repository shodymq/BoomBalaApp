import { computed, ref } from 'vue';
import { defineStore } from 'pinia';

import {
  fetchCurrentAdminUser,
  loginAdmin,
  logoutAdmin,
  refreshAdminSession,
} from '@/features/auth/api/adminAuthApi';
import {
  clearPersistedSession,
  loadPersistedSession,
  savePersistedSession,
} from '@/features/auth/lib/sessionPersistence';
import { resolveAdminApiErrorMessage } from '@/shared/lib/adminApiErrors';
import type {
  AdminAuthResponse,
  AdminCurrentUser,
} from '@/features/auth/types';
import { HttpError } from '@/shared/api/httpClient';

const LOGOUT_REVOKE_TIMEOUT_MS = 5000;
const LOGOUT_NOT_CONFIRMED_MESSAGE =
  'Вы вышли на этом устройстве, но сервер не подтвердил завершение сессии. Она закроется автоматически по истечении срока.';

/**
 * Thrown when an auth operation (login / refresh / restore) finished after the
 * session it belonged to was ended or replaced (PR70-B1). The result has been
 * discarded; callers must not retry with the current session's tokens.
 */
export class StaleSessionError extends Error {
  constructor() {
    super('Сессия изменилась. Повторите действие.');
    this.name = 'StaleSessionError';
  }
}

export const useSessionStore = defineStore('session', () => {
  const accessToken = ref('');
  const refreshToken = ref('');
  const currentUser = ref<AdminCurrentUser | null>(null);
  const isReady = ref(false);
  const isLoading = ref(false);
  const errorMessage = ref('');
  let initializePromise: Promise<void> | null = null;
  // Session epoch: bumped whenever the session identity is ended or replaced
  // (sign-out, new sign-in). Every async operation captures it at start and
  // discards its result if it changed, so a late response can neither revive a
  // signed-out session nor overwrite a newer account's tokens.
  let epoch = 0;
  let refreshInFlight: { epoch: number; promise: Promise<AdminAuthResponse> } | null =
    null;

  const isAuthenticated = computed(() => {
    return Boolean(accessToken.value && currentUser.value);
  });
  const operatorEmail = computed(() => currentUser.value?.email ?? '');
  const operatorName = computed(() => currentUser.value?.full_name ?? '');
  const operatorRole = computed(() => currentUser.value?.role ?? '');

  async function initialize() {
    if (isReady.value) {
      return;
    }
    if (initializePromise) {
      return initializePromise;
    }

    initializePromise = restoreSession().finally(() => {
      isReady.value = true;
      initializePromise = null;
    });

    return initializePromise;
  }

  async function signIn(email: string, password: string) {
    const myEpoch = ++epoch;
    errorMessage.value = '';
    isLoading.value = true;

    try {
      const response = await loginAdmin({
        email: email.trim(),
        password,
      });
      if (myEpoch !== epoch) {
        // Superseded (sign-out or another sign-in): the server created a
        // session nobody owns any more - end it, never adopt it.
        void revokeOrphan(response.access_token);
        throw new StaleSessionError();
      }
      applySession(response);
      isReady.value = true;
    } catch (error) {
      if (myEpoch === epoch) {
        clearSession();
        errorMessage.value = resolveErrorMessage(error);
      }
      throw error;
    } finally {
      if (myEpoch === epoch) {
        isLoading.value = false;
      }
    }
  }

  /**
   * SEC-R1-03: local sign-out is immediate and never blocked by the network,
   * but the server session is revoked too, so a copied token stops working.
   * Resolves true when the server confirmed (or the token was already
   * invalid); false when it could not be reached - then the tokens simply
   * expire on their own and the operator is told so.
   */
  async function signOut(): Promise<boolean> {
    const tokenToRevoke = accessToken.value;
    epoch += 1;
    errorMessage.value = '';
    isLoading.value = false;
    clearSession();
    isReady.value = true;

    if (!tokenToRevoke) {
      return true;
    }

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), LOGOUT_REVOKE_TIMEOUT_MS);
    try {
      await logoutAdmin(tokenToRevoke, controller.signal);
      return true;
    } catch (error) {
      if (isUnauthorized(error)) {
        return true;
      }
      errorMessage.value = LOGOUT_NOT_CONFIRMED_MESSAGE;
      return false;
    } finally {
      clearTimeout(timer);
    }
  }

  async function refreshSession(): Promise<AdminAuthResponse> {
    if (!refreshToken.value) {
      clearSession();
      throw new Error('Сессия истекла. Выполните вход заново.');
    }

    // One refresh per session: concurrent 401s share it (refresh tokens
    // rotate, so a second parallel refresh would fail and look like logout).
    if (refreshInFlight && refreshInFlight.epoch === epoch) {
      return refreshInFlight.promise;
    }

    const myEpoch = epoch;
    const tokenInUse = refreshToken.value;
    const promise = (async () => {
      const response = await refreshAdminSession({ refresh_token: tokenInUse });
      if (myEpoch !== epoch) {
        void revokeOrphan(response.access_token);
        throw new StaleSessionError();
      }
      applySession(response);
      return response;
    })();
    const entry = { epoch: myEpoch, promise };
    refreshInFlight = entry;
    const release = () => {
      if (refreshInFlight === entry) {
        refreshInFlight = null;
      }
    };
    promise.then(release, release);
    return promise;
  }

  async function restoreSession() {
    const myEpoch = epoch;
    const persistedSession = loadPersistedSession();
    if (!persistedSession) {
      clearSession();
      return;
    }

    accessToken.value = persistedSession.accessToken;
    refreshToken.value = persistedSession.refreshToken;
    currentUser.value = persistedSession.currentUser;
    errorMessage.value = '';

    if (accessToken.value) {
      try {
        const user = await fetchCurrentAdminUser(accessToken.value);
        if (myEpoch !== epoch) {
          return;
        }
        currentUser.value = user;
        persistSession();
        return;
      } catch (error) {
        if (myEpoch !== epoch) {
          return;
        }
        if (!isUnauthorized(error) || !refreshToken.value) {
          clearSession();
          return;
        }
      }
    }

    if (refreshToken.value) {
      try {
        await refreshSession();
      } catch (error) {
        if (myEpoch === epoch && !(error instanceof StaleSessionError)) {
          clearSession();
        }
      }
    }
  }

  function applySession(response: AdminAuthResponse) {
    accessToken.value = response.access_token;
    refreshToken.value = response.refresh_token;
    currentUser.value = response.user;
    persistSession();
  }

  function persistSession() {
    if (!accessToken.value || !refreshToken.value) {
      clearPersistedSession();
      return;
    }

    savePersistedSession({
      accessToken: accessToken.value,
      refreshToken: refreshToken.value,
      currentUser: currentUser.value,
    });
  }

  async function revokeOrphan(orphanAccessToken: string) {
    try {
      await logoutAdmin(orphanAccessToken);
    } catch {
      // Best effort: the orphan session expires on its own.
    }
  }

  function clearSession() {
    accessToken.value = '';
    refreshToken.value = '';
    currentUser.value = null;
    clearPersistedSession();
  }

  function isUnauthorized(error: unknown): error is HttpError {
    return error instanceof HttpError && error.status === 401;
  }

  function resolveErrorMessage(error: unknown): string {
    return resolveAdminApiErrorMessage(error, 'Не удалось выполнить запрос.');
  }

  return {
    accessToken,
    currentUser,
    errorMessage,
    initialize,
    isLoading,
    isReady,
    operatorEmail,
    operatorName,
    operatorRole,
    isAuthenticated,
    refreshSession,
    signIn,
    signOut,
  };
});
