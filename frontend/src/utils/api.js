const SUPABASE_URL = (
  import.meta.env.VITE_SUPABASE_URL || 'https://lprlldpivgmplpayhdbb.supabase.co'
).replace(/\/$/, '');
const SUPABASE_KEY =
  import.meta.env.VITE_SUPABASE_PUBLISHABLE_KEY || 'sb_publishable_IRUiPLxzAA7-0lO7zA5Jiw_avh2l1rJ';

const ERROR_PREFIX_RE = /^(AUTH_401|AUTH_403|ERR_\d{3}):/;

function parseRpcErrorMessage(data, fallback) {
  const raw = data?.message || data?.error || data?.details || fallback;
  const match = String(raw).match(ERROR_PREFIX_RE);
  return {
    code: match ? match[1] : null,
    message: String(raw).replace(ERROR_PREFIX_RE, '').trim() || fallback,
  };
}

// Helper para invocar funciones RPC de Supabase con la clave pública (apikey)
async function callRpc(rpcName, params = {}, { isMutation = false, clearOn401 = true } = {}) {
  const response = await fetch(`${SUPABASE_URL}/rest/v1/rpc/${rpcName}`, {
    method: 'POST',
    headers: {
      apikey: SUPABASE_KEY,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(params),
  });

  const text = await response.text();
  let data = null;
  if (text) {
    try {
      data = JSON.parse(text);
    } catch {
      data = { message: text };
    }
  }

  if (!response.ok) {
    const parsed = parseRpcErrorMessage(data, 'Ocurrió un error en Supabase.');
    const token = localStorage.getItem('token');
    if (clearOn401 && parsed.code === 'AUTH_401' && token && typeof window !== 'undefined') {
      localStorage.removeItem('token');
      window.dispatchEvent(new Event('sedes:session-invalid'));
    }
    throw new Error(parsed.message);
  }

  if (isMutation && typeof window !== 'undefined') {
    window.dispatchEvent(new Event('sedes:data-changed'));
  }

  return data;
}

const getToken = () => localStorage.getItem('token') || '';

const api = {
  // Autenticación y Usuarios
  auth: {
    login: (username, password) =>
      callRpc(
        'api_auth_login',
        { p_username: username, p_password: password },
        { isMutation: false, clearOn401: false }
      ),
    logout: () =>
      callRpc('api_auth_logout', { p_token: getToken() }, { isMutation: false, clearOn401: false }),
    me: () => callRpc('api_auth_me', { p_token: getToken() }),
    getUsers: () => callRpc('api_auth_users_list', { p_token: getToken() }),
    createUser: (userData) =>
      callRpc(
        'api_auth_users_create',
        {
          p_token: getToken(),
          p_username: userData.username,
          p_password: userData.password,
          p_nombre_completo: userData.nombre_completo,
          p_rol: userData.rol,
        },
        { isMutation: true }
      ),
    updateUser: (id, userData) =>
      callRpc(
        'api_auth_users_update',
        {
          p_token: getToken(),
          p_id: Number(id),
          p_nombre_completo: userData.nombre_completo,
          p_rol: userData.rol,
          p_password: userData.password || null,
        },
        { isMutation: true }
      ),
    toggleUser: (id) =>
      callRpc(
        'api_auth_users_toggle',
        { p_token: getToken(), p_id: Number(id) },
        { isMutation: true }
      ),
    deleteUser: (id) =>
      callRpc(
        'api_auth_users_delete',
        { p_token: getToken(), p_id: Number(id) },
        { isMutation: true }
      ),
  },

  // Pacientes y Trámites
  pacientes: {
    list: (filters = {}) =>
      callRpc('api_pacientes_list', {
        p_token: getToken(),
        p_query: filters.query || null,
        p_mercado: filters.mercado || null,
        p_ocupacion: filters.ocupacion || null,
        p_filtro_estado: filters.filtro_estado || null,
      }),
    getAprobados: () => callRpc('api_pacientes_aprobados', { p_token: getToken() }),
    get: (id) =>
      callRpc('api_pacientes_get', {
        p_token: getToken(),
        p_id: Number(id),
      }),
    register: (patientData) =>
      callRpc(
        'api_pacientes_register',
        {
          p_token: getToken(),
          p_payload: patientData,
        },
        { isMutation: true }
      ),
    openTramite: (id, tramiteData) =>
      callRpc(
        'api_pacientes_open_tramite',
        {
          p_token: getToken(),
          p_id: Number(id),
          p_payload: tramiteData,
        },
        { isMutation: true }
      ),
  },

  // Entrega física de carnets aprobados
  entregasCarnets: {
    list: (filters = {}) =>
      callRpc('api_entregas_list', {
        p_token: getToken(),
        p_estado: filters.estado || 'pendiente',
        p_query: filters.query || null,
      }),
    markDelivered: (tramiteId) =>
      callRpc(
        'api_entregas_mark_delivered',
        {
          p_token: getToken(),
          p_tramite_id: Number(tramiteId),
        },
        { isMutation: true }
      ),
    undoDelivery: (tramiteId) =>
      callRpc(
        'api_entregas_undo_delivery',
        {
          p_token: getToken(),
          p_tramite_id: Number(tramiteId),
        },
        { isMutation: true }
      ),
  },

  // Laboratorio
  laboratorios: {
    getPendientes: () => callRpc('api_laboratorios_pendientes', { p_token: getToken() }),
    saveResults: (tramiteId, labData) =>
      callRpc(
        'api_laboratorios_save',
        {
          p_token: getToken(),
          p_tramite_id: Number(tramiteId),
          p_payload: labData,
        },
        { isMutation: true }
      ),
  },

  // Medicina / Consulta
  consultas: {
    getPendientes: () => callRpc('api_consultas_pendientes', { p_token: getToken() }),
    saveConsult: (tramiteId, consultData) =>
      callRpc(
        'api_consultas_save',
        {
          p_token: getToken(),
          p_tramite_id: Number(tramiteId),
          p_payload: consultData,
        },
        { isMutation: true }
      ),
  },

  // Estadísticas e Informes
  estadisticas: {
    getResumen: () => callRpc('api_estadisticas_resumen', { p_token: getToken() }),
    getMensuales: () => callRpc('api_estadisticas_mensuales', { p_token: getToken() }),
    getLabResumen: () => callRpc('api_estadisticas_lab_resumen', { p_token: getToken() }),
    getDiagnosticos: () => callRpc('api_estadisticas_diagnosticos', { p_token: getToken() }),
    getRubros: () => callRpc('api_estadisticas_rubros_mercados', { p_token: getToken() }),
    getForm303: (mes) =>
      callRpc('api_estadisticas_formulario303', {
        p_token: getToken(),
        p_mes: mes || null,
      }),
    getAuditoria: () => callRpc('api_estadisticas_auditoria', { p_token: getToken() }),
  },
};

export default api;
