import { httpClient } from '@/shared/api/httpClient';

import type {
  AdminAuthResponse,
  AdminCurrentUser,
  AdminLoginPayload,
  AdminRefreshPayload,
} from '@/features/auth/types';

const ADMIN_AUTH_BASE_PATH = '/admin/auth';

export function loginAdmin(payload: AdminLoginPayload): Promise<AdminAuthResponse> {
  return httpClient<AdminAuthResponse>({
    path: `${ADMIN_AUTH_BASE_PATH}/login`,
    method: 'POST',
    body: JSON.stringify(payload),
  });
}

export function refreshAdminSession(
  payload: AdminRefreshPayload,
): Promise<AdminAuthResponse> {
  return httpClient<AdminAuthResponse>({
    path: `${ADMIN_AUTH_BASE_PATH}/refresh`,
    method: 'POST',
    body: JSON.stringify(payload),
  });
}

export function fetchCurrentAdminUser(accessToken: string): Promise<AdminCurrentUser> {
  return httpClient<AdminCurrentUser>({
    path: `${ADMIN_AUTH_BASE_PATH}/current-user`,
    method: 'GET',
    headers: {
      Authorization: `Bearer ${accessToken}`,
    },
  });
}

/**
 * Revokes the server-side session behind this access token (SEC-R1-03).
 * After a 204 both the access and the refresh token are rejected.
 */
export function logoutAdmin(accessToken: string, signal?: AbortSignal): Promise<void> {
  return httpClient<void>({
    path: `${ADMIN_AUTH_BASE_PATH}/logout`,
    method: 'POST',
    headers: {
      Authorization: `Bearer ${accessToken}`,
    },
    signal,
  });
}
