-- ============================================================================
-- BACKEND COMPLETO EN SUPABASE (PostgreSQL + RLS + RPC SECURITY DEFINER)
-- Sistema de Carnet Sanitario SEDES Beni
-- Ejecutar completo en Supabase -> SQL Editor -> New query -> Run
-- ============================================================================

BEGIN;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ----------------------------------------------------------------------------
-- 1. TABLAS PRINCIPALES
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.schema_migrations (
    version VARCHAR(100) PRIMARY KEY,
    applied_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.usuarios (
    id SERIAL PRIMARY KEY,
    nombre_usuario VARCHAR(50) NOT NULL UNIQUE,
    password_hash VARCHAR(255) NOT NULL,
    nombre_completo VARCHAR(150) NOT NULL,
    rol VARCHAR(20) NOT NULL CHECK (rol IN ('admin', 'laboratorio', 'medico')),
    activo BOOLEAN NOT NULL DEFAULT TRUE,
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.sesiones (
    token_hash TEXT PRIMARY KEY,
    usuario_id INTEGER NOT NULL REFERENCES public.usuarios(id) ON DELETE CASCADE,
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.pacientes (
    id SERIAL PRIMARY KEY,
    cedula_identidad VARCHAR(15) NOT NULL,
    cedula_complemento VARCHAR(5),
    ci_expedido VARCHAR(5) NOT NULL,
    nombres VARCHAR(100) NOT NULL,
    apellidos VARCHAR(100) NOT NULL,
    fecha_nacimiento DATE NOT NULL,
    genero VARCHAR(100),
    telefono VARCHAR(20),
    ocupacion VARCHAR(100),
    empresa_trabajo VARCHAR(150),
    mercado VARCHAR(100),
    foto_url TEXT,
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT pacientes_ci_complemento_key UNIQUE (cedula_identidad, cedula_complemento)
);

CREATE TABLE IF NOT EXISTS public.tramites (
    numero_carnet_sanitario VARCHAR(20) PRIMARY KEY,
    paciente_id INTEGER NOT NULL REFERENCES public.pacientes(id) ON DELETE RESTRICT,
    tipo_tramite VARCHAR(20) NOT NULL CHECK (tipo_tramite IN ('Apertura', 'Renovación')),
    estado VARCHAR(30) NOT NULL DEFAULT 'Pendiente Laboratorio'
        CONSTRAINT tramites_estado_compat_check
        CHECK (estado IN ('Pendiente Laboratorio', 'Pendiente Medicina', 'Aprobado', 'Rechazado')),
    observaciones TEXT,
    fecha_inicio DATE NOT NULL DEFAULT CURRENT_DATE,
    fecha_emision DATE,
    fecha_vencimiento DATE,
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    id SERIAL NOT NULL UNIQUE,
    codigo_carnet VARCHAR(30) UNIQUE,
    costo_bs NUMERIC(10,2) NOT NULL DEFAULT 30.00,
    estado_entrega VARCHAR(30),
    fecha_entrega TIMESTAMPTZ,
    entregado_por INTEGER CONSTRAINT tramites_entregado_por_fkey REFERENCES public.usuarios(id) ON DELETE SET NULL,
    recibido_por VARCHAR(150),
    observacion_entrega TEXT,
    CONSTRAINT tramites_estado_entrega_check
        CHECK (estado_entrega IS NULL OR estado_entrega IN ('Pendiente de entrega', 'Entregado'))
);

CREATE TABLE IF NOT EXISTS public.quimica_sanguinea (
    id_sanguinea SERIAL PRIMARY KEY,
    glucosa NUMERIC(6,2),
    urea NUMERIC(6,2),
    creatinina NUMERIC(6,2),
    grupo_sanguineo VARCHAR(2) CHECK (grupo_sanguineo IN ('A', 'B', 'AB', 'O')),
    factor_rh VARCHAR(1) CHECK (factor_rh IN ('+', '-')),
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.coproparasitologico (
    id_coproparasitologico SERIAL PRIMARY KEY,
    aspecto VARCHAR(50),
    moco BOOLEAN,
    sangre_macroscopica BOOLEAN,
    examen_microscopico_directo TEXT,
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.laboratorios (
    id SERIAL PRIMARY KEY,
    tramite_id VARCHAR(20) NOT NULL REFERENCES public.tramites(numero_carnet_sanitario) ON DELETE CASCADE,
    quimica_sanguinea_id INTEGER REFERENCES public.quimica_sanguinea(id_sanguinea) ON DELETE RESTRICT,
    coproparasitologico_id INTEGER REFERENCES public.coproparasitologico(id_coproparasitologico) ON DELETE RESTRICT,
    vih_resultado VARCHAR(20),
    operador_id INTEGER NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
    observaciones TEXT,
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    vih_realizado BOOLEAN,
    vih_consentimiento BOOLEAN,
    vih_mostrar_en_registro_medico BOOLEAN,
    datos_compatibilidad JSONB NOT NULL DEFAULT '{}'::jsonb
);

CREATE TABLE IF NOT EXISTS public.laboratorio_otros_analisis (
    id SERIAL PRIMARY KEY,
    laboratorio_id INTEGER NOT NULL REFERENCES public.laboratorios(id) ON DELETE CASCADE,
    analisis VARCHAR(100) NOT NULL,
    resultado TEXT NOT NULL,
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.examen_revision_general (
    id_examen SERIAL PRIMARY KEY,
    evaluacion_dermica TEXT,
    evaluacion_respiratoria TEXT,
    evaluacion_cardiovascular TEXT,
    evaluacion_gastrointestinal TEXT,
    peso NUMERIC(5,2),
    altura NUMERIC(4,2),
    presion VARCHAR(10),
    temperatura NUMERIC(4,1),
    pulso INTEGER,
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS public.consultas_medicas (
    id SERIAL PRIMARY KEY,
    tramite_id VARCHAR(20) NOT NULL REFERENCES public.tramites(numero_carnet_sanitario) ON DELETE CASCADE,
    medico_id INTEGER NOT NULL REFERENCES public.usuarios(id) ON DELETE RESTRICT,
    examen_revision_general_id INTEGER REFERENCES public.examen_revision_general(id_examen) ON DELETE RESTRICT,
    antecedentes_patologicos TEXT,
    diagnostico TEXT,
    aprobado BOOLEAN,
    fecha_consulta TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    examen_fisico_legacy JSONB,
    firma_medico TEXT
);

CREATE TABLE IF NOT EXISTS public.logs_auditoria (
    id SERIAL PRIMARY KEY,
    usuario_id INTEGER REFERENCES public.usuarios(id) ON DELETE SET NULL,
    accion VARCHAR(100) NOT NULL,
    detalles TEXT,
    ip_address VARCHAR(45),
    fecha_registro TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- ----------------------------------------------------------------------------
-- 2. ÍNDICES
-- ----------------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS idx_sesiones_usuario_id ON public.sesiones(usuario_id);
CREATE INDEX IF NOT EXISTS idx_sesiones_expires_at ON public.sesiones(expires_at);
CREATE UNIQUE INDEX IF NOT EXISTS idx_tramites_id_compat ON public.tramites(id);
CREATE UNIQUE INDEX IF NOT EXISTS idx_quimica_sanguinea_por_laboratorio
    ON public.laboratorios(quimica_sanguinea_id) WHERE quimica_sanguinea_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS idx_coproparasitologico_por_laboratorio
    ON public.laboratorios(coproparasitologico_id) WHERE coproparasitologico_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_pacientes_ci ON public.pacientes(cedula_identidad, cedula_complemento);
CREATE INDEX IF NOT EXISTS idx_pacientes_nombres ON public.pacientes(nombres, apellidos);
CREATE INDEX IF NOT EXISTS idx_tramites_paciente_id ON public.tramites(paciente_id);
CREATE INDEX IF NOT EXISTS idx_tramites_estado ON public.tramites(estado);
CREATE INDEX IF NOT EXISTS idx_tramites_entrega_pendiente
    ON public.tramites(fecha_emision, id)
    WHERE estado = 'Aprobado' AND estado_entrega = 'Pendiente de entrega';
CREATE INDEX IF NOT EXISTS idx_laboratorios_tramite_id ON public.laboratorios(tramite_id);
CREATE INDEX IF NOT EXISTS idx_laboratorios_operador_id ON public.laboratorios(operador_id);
CREATE INDEX IF NOT EXISTS idx_lab_otros_laboratorio_id ON public.laboratorio_otros_analisis(laboratorio_id);
CREATE INDEX IF NOT EXISTS idx_consultas_tramite_id ON public.consultas_medicas(tramite_id);
CREATE INDEX IF NOT EXISTS idx_consultas_medico_id ON public.consultas_medicas(medico_id);
CREATE INDEX IF NOT EXISTS idx_logs_usuario_id ON public.logs_auditoria(usuario_id);

-- ----------------------------------------------------------------------------
-- 3. SEGURIDAD: BLOQUEAR ACCESO DIRECTO A TABLAS DESDE LA CLAVE PÚBLICA
-- ----------------------------------------------------------------------------
ALTER TABLE public.schema_migrations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.usuarios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sesiones ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.pacientes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.tramites ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.quimica_sanguinea ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.coproparasitologico ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.laboratorios ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.laboratorio_otros_analisis ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.examen_revision_general ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.consultas_medicas ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.logs_auditoria ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON TABLE
    public.schema_migrations,
    public.usuarios,
    public.sesiones,
    public.pacientes,
    public.tramites,
    public.quimica_sanguinea,
    public.coproparasitologico,
    public.laboratorios,
    public.laboratorio_otros_analisis,
    public.examen_revision_general,
    public.consultas_medicas,
    public.logs_auditoria
FROM anon, authenticated;

-- ----------------------------------------------------------------------------
-- 4. FUNCIONES INTERNAS DE SESIÓN, AUDITORÍA Y PARSEO
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public._api_require_session(
    p_token TEXT,
    p_allowed_roles TEXT[] DEFAULT NULL
)
RETURNS TABLE (
    usuario_id INTEGER,
    nombre_usuario VARCHAR,
    nombre_completo VARCHAR,
    rol VARCHAR
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_token_hash TEXT;
    v_row RECORD;
BEGIN
    IF p_token IS NULL OR btrim(p_token) = '' THEN
        RAISE EXCEPTION 'AUTH_401:Acceso denegado. No se proporcionó un token.';
    END IF;

    v_token_hash := encode(digest(convert_to(btrim(p_token), 'UTF8'), 'sha256'), 'hex');

    SELECT u.id, u.nombre_usuario, u.nombre_completo, u.rol, u.activo, s.expires_at
    INTO v_row
    FROM public.sesiones s
    JOIN public.usuarios u ON u.id = s.usuario_id
    WHERE s.token_hash = v_token_hash;

    IF NOT FOUND OR v_row.expires_at <= CURRENT_TIMESTAMP THEN
        IF FOUND THEN
            DELETE FROM public.sesiones WHERE token_hash = v_token_hash;
        END IF;
        RAISE EXCEPTION 'AUTH_401:Token inválido o expirado.';
    END IF;

    IF NOT v_row.activo THEN
        RAISE EXCEPTION 'AUTH_401:La cuenta ya no está activa. Inicia sesión con una cuenta vigente.';
    END IF;

    IF p_allowed_roles IS NOT NULL AND NOT (v_row.rol = ANY(p_allowed_roles)) THEN
        RAISE EXCEPTION 'AUTH_403:No tienes permisos para realizar esta acción.';
    END IF;

    usuario_id := v_row.id;
    nombre_usuario := v_row.nombre_usuario;
    nombre_completo := v_row.nombre_completo;
    rol := v_row.rol;
    RETURN NEXT;
END;
$$;

CREATE OR REPLACE FUNCTION public._api_log_auditoria(
    p_usuario_id INTEGER,
    p_accion TEXT,
    p_detalles TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    INSERT INTO public.logs_auditoria (usuario_id, accion, detalles, ip_address)
    VALUES (p_usuario_id, p_accion, p_detalles, 'supabase-rpc');
END;
$$;

CREATE OR REPLACE FUNCTION public._api_nullable_boolean(p_val TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
IMMUTABLE
AS $$
DECLARE
    v_norm TEXT;
BEGIN
    IF p_val IS NULL OR btrim(p_val) = '' THEN
        RETURN NULL;
    END IF;
    v_norm := lower(btrim(p_val));
    IF v_norm IN ('true', 't', '1', 'si', 'sí', 'positivo', 'presente') THEN
        RETURN TRUE;
    ELSIF v_norm IN ('false', 'f', '0', 'no', 'negativo', 'ausente') THEN
        RETURN FALSE;
    END IF;
    RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public._api_require_session(TEXT, TEXT[]) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._api_log_auditoria(INTEGER, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public._api_nullable_boolean(TEXT) FROM PUBLIC, anon, authenticated;

-- ----------------------------------------------------------------------------
-- 5. RPCs DE AUTENTICACIÓN Y GESTIÓN DE USUARIOS
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_auth_login(
    p_username TEXT,
    p_password TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_user RECORD;
    v_raw_token TEXT;
    v_token_hash TEXT;
BEGIN
    IF p_username IS NULL OR btrim(p_username) = '' OR p_password IS NULL OR p_password = '' THEN
        RAISE EXCEPTION 'ERR_400:Usuario y contraseña son requeridos.';
    END IF;

    SELECT id, nombre_usuario, password_hash, nombre_completo, rol, activo
    INTO v_user
    FROM public.usuarios
    WHERE nombre_usuario = lower(btrim(p_username));

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_401:Credenciales inválidas.';
    END IF;

    IF NOT v_user.activo THEN
        RAISE EXCEPTION 'ERR_403:El usuario se encuentra inactivo.';
    END IF;

    IF crypt(p_password, v_user.password_hash) <> v_user.password_hash THEN
        RAISE EXCEPTION 'ERR_401:Credenciales inválidas.';
    END IF;

    DELETE FROM public.sesiones
    WHERE usuario_id = v_user.id AND expires_at <= CURRENT_TIMESTAMP;

    v_raw_token := encode(gen_random_bytes(32), 'hex');
    v_token_hash := encode(digest(convert_to(v_raw_token, 'UTF8'), 'sha256'), 'hex');

    INSERT INTO public.sesiones (token_hash, usuario_id, expires_at)
    VALUES (v_token_hash, v_user.id, CURRENT_TIMESTAMP + INTERVAL '8 hours');

    PERFORM public._api_log_auditoria(
        v_user.id,
        'LOGIN',
        format('Usuario %s inició sesión exitosamente', v_user.nombre_usuario)
    );

    RETURN jsonb_build_object(
        'token', v_raw_token,
        'user', jsonb_build_object(
            'id', v_user.id,
            'username', v_user.nombre_usuario,
            'nombre_completo', v_user.nombre_completo,
            'rol', v_user.rol
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_auth_me(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_session RECORD;
BEGIN
    SELECT * INTO v_session FROM public._api_require_session(p_token);
    RETURN jsonb_build_object(
        'id', v_session.usuario_id,
        'username', v_session.nombre_usuario,
        'nombre_completo', v_session.nombre_completo,
        'rol', v_session.rol,
        'activo', TRUE
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_auth_logout(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    IF p_token IS NOT NULL AND btrim(p_token) <> '' THEN
        DELETE FROM public.sesiones
        WHERE token_hash = encode(digest(convert_to(btrim(p_token), 'UTF8'), 'sha256'), 'hex');
    END IF;
    RETURN jsonb_build_object('ok', TRUE);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_auth_users_list(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    PERFORM public._api_require_session(p_token, ARRAY['admin']);
    RETURN COALESCE((
        SELECT jsonb_agg(
            jsonb_build_object(
                'id', id,
                'username', nombre_usuario,
                'nombre_completo', nombre_completo,
                'rol', rol,
                'activo', activo,
                'created_at', fecha_registro
            )
            ORDER BY id ASC
        )
        FROM public.usuarios
    ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_auth_users_create(
    p_token TEXT,
    p_username TEXT,
    p_password TEXT,
    p_nombre_completo TEXT,
    p_rol TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_username TEXT;
    v_created RECORD;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin']);

    v_username := lower(btrim(COALESCE(p_username, '')));
    IF v_username = '' OR p_password IS NULL OR btrim(p_password) = ''
       OR p_nombre_completo IS NULL OR btrim(p_nombre_completo) = ''
       OR p_rol IS NULL OR btrim(p_rol) = '' THEN
        RAISE EXCEPTION 'ERR_400:Todos los campos son obligatorios.';
    END IF;

    IF NULLIF(btrim(COALESCE(p_nombre_completo, '')), '') IS NULL THEN
        RAISE EXCEPTION 'ERR_400:El nombre completo es obligatorio.';
    END IF;
    IF p_rol IS NULL OR p_rol NOT IN ('admin', 'laboratorio', 'medico') THEN
        RAISE EXCEPTION 'ERR_400:Rol no válido.';
    END IF;

    IF EXISTS (SELECT 1 FROM public.usuarios WHERE nombre_usuario = v_username) THEN
        RAISE EXCEPTION 'ERR_400:El nombre de usuario ya está registrado.';
    END IF;

    INSERT INTO public.usuarios (nombre_usuario, password_hash, nombre_completo, rol, activo)
    VALUES (
        v_username,
        crypt(p_password, gen_salt('bf', 10)),
        btrim(p_nombre_completo),
        p_rol,
        TRUE
    )
    RETURNING id, nombre_usuario, nombre_completo, rol, activo
    INTO v_created;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'CREAR_USUARIO',
        format('Creó al usuario %s con rol %s', v_username, p_rol)
    );

    RETURN jsonb_build_object(
        'id', v_created.id,
        'username', v_created.nombre_usuario,
        'nombre_completo', v_created.nombre_completo,
        'rol', v_created.rol,
        'activo', v_created.activo
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_auth_users_update(
    p_token TEXT,
    p_id INTEGER,
    p_nombre_completo TEXT,
    p_rol TEXT,
    p_password TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_target RECORD;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin']);

    SELECT id, nombre_usuario INTO v_target FROM public.usuarios WHERE id = p_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_404:Usuario no encontrado.';
    END IF;

    IF NULLIF(btrim(COALESCE(p_nombre_completo, '')), '') IS NULL THEN
        RAISE EXCEPTION 'ERR_400:El nombre completo es obligatorio.';
    END IF;
    IF p_rol IS NULL OR p_rol NOT IN ('admin', 'laboratorio', 'medico') THEN
        RAISE EXCEPTION 'ERR_400:Rol no válido.';
    END IF;

    IF p_password IS NOT NULL AND btrim(p_password) <> '' THEN
        UPDATE public.usuarios
        SET nombre_completo = btrim(p_nombre_completo),
            rol = p_rol,
            password_hash = crypt(p_password, gen_salt('bf', 10))
        WHERE id = p_id;
    ELSE
        UPDATE public.usuarios
        SET nombre_completo = btrim(p_nombre_completo),
            rol = p_rol
        WHERE id = p_id;
    END IF;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'MODIFICAR_USUARIO',
        format('Modificó al usuario %s (ID: %s)', v_target.nombre_usuario, p_id)
    );

    RETURN jsonb_build_object('message', 'Usuario actualizado correctamente.');
END;
$$;

CREATE OR REPLACE FUNCTION public.api_auth_users_toggle(
    p_token TEXT,
    p_id INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_target RECORD;
    v_nuevo BOOLEAN;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin']);

    SELECT id, nombre_usuario, activo INTO v_target FROM public.usuarios WHERE id = p_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_404:Usuario no encontrado.';
    END IF;

    IF p_id = v_actor.usuario_id THEN
        RAISE EXCEPTION 'ERR_400:No puedes desactivar tu propio usuario.';
    END IF;

    v_nuevo := NOT v_target.activo;
    UPDATE public.usuarios SET activo = v_nuevo WHERE id = p_id;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'TOGGLE_USUARIO',
        format('Cambió estado de usuario %s a %s', v_target.nombre_usuario, CASE WHEN v_nuevo THEN 'Activo' ELSE 'Inactivo' END)
    );

    RETURN jsonb_build_object(
        'message',
        format('Usuario %s correctamente.', CASE WHEN v_nuevo THEN 'activado' ELSE 'desactivado' END)
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_auth_users_delete(
    p_token TEXT,
    p_id INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_deleted RECORD;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin']);

    IF p_id IS NULL OR p_id < 1 THEN
        RAISE EXCEPTION 'ERR_400:ID de usuario inválido.';
    END IF;
    IF p_id = v_actor.usuario_id THEN
        RAISE EXCEPTION 'ERR_400:No puedes eliminar tu propia cuenta.';
    END IF;

    DELETE FROM public.usuarios
    WHERE id = p_id
    RETURNING id, nombre_usuario, nombre_completo, rol
    INTO v_deleted;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_404:Usuario no encontrado.';
    END IF;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'ELIMINAR_USUARIO',
        format('Eliminó la cuenta %s (ID: %s, rol: %s)', v_deleted.nombre_usuario, v_deleted.id, v_deleted.rol)
    );

    RETURN jsonb_build_object('message', format('La cuenta de %s fue eliminada.', v_deleted.nombre_usuario));
EXCEPTION
    WHEN foreign_key_violation THEN
        RAISE EXCEPTION 'ERR_400:No se puede eliminar la cuenta porque tiene registros médicos o de laboratorio asociados. Puedes desactivarla.';
END;
$$;

-- ----------------------------------------------------------------------------
-- 6. RPCs DE PACIENTES Y TRÁMITES
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_pacientes_list(
    p_token TEXT,
    p_query TEXT DEFAULT NULL,
    p_mercado TEXT DEFAULT NULL,
    p_ocupacion TEXT DEFAULT NULL,
    p_filtro_estado TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_search TEXT := NULLIF(btrim(COALESCE(p_query, '')), '');
    v_mercado TEXT := NULLIF(btrim(COALESCE(p_mercado, '')), '');
    v_ocupacion TEXT := NULLIF(btrim(COALESCE(p_ocupacion, '')), '');
BEGIN
    PERFORM public._api_require_session(p_token);

    RETURN COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'id', p.id,
                'cedula_identidad', p.cedula_identidad,
                'cedula_complemento', p.cedula_complemento,
                'ci_expedido', p.ci_expedido,
                'nombres', p.nombres,
                'apellidos', p.apellidos,
                'fecha_nacimiento', p.fecha_nacimiento,
                'genero', p.genero,
                'telefono', p.telefono,
                'ocupacion', p.ocupacion,
                'empresa_trabajo', p.empresa_trabajo,
                'mercado', p.mercado,
                'foto_url', p.foto_url,
                'fecha_registro', p.fecha_registro,
                'ci', CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END,
                'ci_exp', p.ci_expedido,
                'created_at', p.fecha_registro,
                'tramite_id', t.id,
                'tipo_tramite', t.tipo_tramite,
                'estado', t.estado,
                'codigo_carnet', t.codigo_carnet,
                'fecha_vencimiento', t.fecha_vencimiento,
                'numero_carnet_fisico', t.numero_carnet_sanitario,
                'ultimo_codigo_carnet', t_prev.codigo_carnet,
                'ultima_fecha_vencimiento', t_prev.fecha_vencimiento,
                'ultimo_numero_carnet_fisico', t_prev.numero_carnet_sanitario
            ) AS row_json
            FROM public.pacientes p
            LEFT JOIN LATERAL (
                SELECT id, tipo_tramite, estado, codigo_carnet, fecha_vencimiento,
                       numero_carnet_sanitario, fecha_registro
                FROM public.tramites
                WHERE paciente_id = p.id
                ORDER BY fecha_registro DESC, id DESC
                LIMIT 1
            ) t ON TRUE
            LEFT JOIN LATERAL (
                SELECT codigo_carnet, fecha_vencimiento, numero_carnet_sanitario, fecha_registro
                FROM public.tramites
                WHERE paciente_id = p.id AND estado = 'Aprobado'
                ORDER BY fecha_vencimiento DESC NULLS LAST, fecha_registro DESC
                LIMIT 1
            ) t_prev ON TRUE
            WHERE (
                v_search IS NULL OR (
                    (CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END) ILIKE '%' || v_search || '%'
                    OR p.nombres ILIKE '%' || v_search || '%'
                    OR p.apellidos ILIKE '%' || v_search || '%'
                    OR p.empresa_trabajo ILIKE '%' || v_search || '%'
                    OR t.numero_carnet_sanitario ILIKE '%' || v_search || '%'
                    OR t.codigo_carnet ILIKE '%' || v_search || '%'
                    OR EXISTS (
                        SELECT 1 FROM public.tramites tr
                        WHERE tr.paciente_id = p.id
                          AND (tr.numero_carnet_sanitario ILIKE '%' || v_search || '%' OR tr.codigo_carnet ILIKE '%' || v_search || '%')
                    )
                )
            )
            AND (v_mercado IS NULL OR p.mercado ILIKE '%' || v_mercado || '%')
            AND (v_ocupacion IS NULL OR p.ocupacion ILIKE '%' || v_ocupacion || '%')
            AND (
                p_filtro_estado IS NULL
                OR p_filtro_estado = ''
                OR (p_filtro_estado = 'vencidos' AND (
                    (t.estado = 'Aprobado' AND t.fecha_vencimiento < CURRENT_DATE)
                    OR (t_prev.fecha_vencimiento IS NOT NULL AND t_prev.fecha_vencimiento < CURRENT_DATE
                        AND (t.estado IS NULL OR t.estado NOT IN ('Aprobado', 'Pendiente Laboratorio', 'Pendiente Medicina')))
                ))
                OR (p_filtro_estado = 'vigentes' AND t.estado = 'Aprobado' AND t.fecha_vencimiento >= CURRENT_DATE)
                OR (p_filtro_estado = 'en_tramite' AND t.estado IN ('Pendiente Laboratorio', 'Pendiente Medicina'))
            )
            ORDER BY p.fecha_registro DESC
            LIMIT 150
        ) q
    ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_pacientes_aprobados(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    PERFORM public._api_require_session(p_token);

    RETURN COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'tramite_id', t.id,
                'tipo_tramite', t.tipo_tramite,
                'codigo_carnet', t.codigo_carnet,
                'estado', t.estado,
                'numero_carnet_fisico', t.numero_carnet_sanitario,
                'fecha_emision', t.fecha_emision,
                'fecha_vencimiento', t.fecha_vencimiento,
                'paciente_id', p.id,
                'ci', CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END,
                'ci_exp', p.ci_expedido,
                'nombres', p.nombres,
                'apellidos', p.apellidos,
                'foto_url', p.foto_url,
                'ocupacion', p.ocupacion,
                'empresa_trabajo', p.empresa_trabajo,
                'mercado', p.mercado,
                'quimica_sanguinea', COALESCE(
                    l.datos_compatibilidad->'quimica_sanguinea',
                    jsonb_build_object(
                        'glucosa', q.glucosa,
                        'urea', q.urea,
                        'creatinina', q.creatinina,
                        'grupo_sanguineo', q.grupo_sanguineo,
                        'factor_rh', q.factor_rh
                    )
                ),
                'firma_medico', c.firma_medico
            ) AS row_json
            FROM public.tramites t
            JOIN public.pacientes p ON p.id = t.paciente_id
            LEFT JOIN LATERAL (
                SELECT * FROM public.laboratorios
                WHERE tramite_id = t.numero_carnet_sanitario
                ORDER BY fecha_registro DESC, id DESC
                LIMIT 1
            ) l ON TRUE
            LEFT JOIN public.quimica_sanguinea q ON q.id_sanguinea = l.quimica_sanguinea_id
            LEFT JOIN LATERAL (
                SELECT firma_medico FROM public.consultas_medicas
                WHERE tramite_id = t.numero_carnet_sanitario
                ORDER BY fecha_consulta DESC, id DESC
                LIMIT 1
            ) c ON TRUE
            WHERE t.estado = 'Aprobado'
               OR (t.estado = 'Pendiente Medicina' AND EXISTS (
                   SELECT 1 FROM public.laboratorios lab_reg
                   WHERE lab_reg.tramite_id = t.numero_carnet_sanitario
               ))
            ORDER BY t.fecha_emision DESC NULLS LAST, t.id DESC
        ) q
    ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_pacientes_get(
    p_token TEXT,
    p_id INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_paciente JSONB;
    v_historial JSONB;
BEGIN
    PERFORM public._api_require_session(p_token);

    SELECT jsonb_build_object(
        'id', p.id,
        'cedula_identidad', p.cedula_identidad,
        'cedula_complemento', p.cedula_complemento,
        'ci_expedido', p.ci_expedido,
        'nombres', p.nombres,
        'apellidos', p.apellidos,
        'fecha_nacimiento', p.fecha_nacimiento,
        'genero', p.genero,
        'telefono', p.telefono,
        'ocupacion', p.ocupacion,
        'empresa_trabajo', p.empresa_trabajo,
        'mercado', p.mercado,
        'foto_url', p.foto_url,
        'fecha_registro', p.fecha_registro,
        'ci', CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END,
        'ci_exp', p.ci_expedido,
        'created_at', p.fecha_registro
    )
    INTO v_paciente
    FROM public.pacientes p
    WHERE p.id = p_id;

    IF v_paciente IS NULL THEN
        RAISE EXCEPTION 'ERR_404:Paciente no encontrado.';
    END IF;

    v_historial := COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'id', t.id,
                'numero_carnet_fisico', t.numero_carnet_sanitario,
                'tipo_tramite', t.tipo_tramite,
                'codigo_carnet', t.codigo_carnet,
                'estado', t.estado,
                'costo_bs', t.costo_bs,
                'fecha_inicio', t.fecha_inicio,
                'fecha_emision', t.fecha_emision,
                'fecha_vencimiento', t.fecha_vencimiento,
                'lab_id', l.id,
                'quimica_sanguinea', COALESCE(
                    l.datos_compatibilidad->'quimica_sanguinea',
                    jsonb_build_object(
                        'glucosa', q.glucosa, 'urea', q.urea, 'creatinina', q.creatinina,
                        'grupo_sanguineo', q.grupo_sanguineo, 'factor_rh', q.factor_rh
                    )
                ),
                'coproparasitologico', COALESCE(
                    l.datos_compatibilidad->'coproparasitologico',
                    jsonb_build_object(
                        'aspecto', cp.aspecto, 'moco', cp.moco, 'sangre_macroscopica', cp.sangre_macroscopica,
                        'examen_microscopico', cp.examen_microscopico_directo, 'parasito', cp.examen_microscopico_directo
                    )
                ),
                'vih', COALESCE(
                    l.datos_compatibilidad->'vih',
                    jsonb_build_object(
                        'realizado', l.vih_realizado, 'resultado', l.vih_resultado,
                        'consentimiento', l.vih_consentimiento,
                        'mostrar_en_registro_medico', l.vih_mostrar_en_registro_medico
                    )
                ),
                'lab_observaciones', l.observaciones,
                'lab_fecha', l.fecha_registro,
                'otros_analisis', COALESCE(oa.otros_analisis, '[]'::jsonb),
                'consulta_id', c.id,
                'antecedentes_patologicos', c.antecedentes_patologicos,
                'diagnostico', c.diagnostico,
                'aprobado', c.aprobado,
                'firma_medico', c.firma_medico,
                'fecha_consulta', c.fecha_consulta,
                'revision_general', CASE WHEN e.id_examen IS NULL THEN NULL ELSE jsonb_build_object(
                    'evaluacion_dermica', e.evaluacion_dermica,
                    'evaluacion_respiratoria', e.evaluacion_respiratoria,
                    'evaluacion_cardiovascular', e.evaluacion_cardiovascular,
                    'evaluacion_gastrointestinal', e.evaluacion_gastrointestinal,
                    'peso', e.peso, 'altura', e.altura, 'presion', e.presion,
                    'temperatura', e.temperatura, 'pulso', e.pulso
                ) END
            ) AS row_json
            FROM public.tramites t
            LEFT JOIN LATERAL (
                SELECT * FROM public.laboratorios
                WHERE tramite_id = t.numero_carnet_sanitario
                ORDER BY fecha_registro DESC, id DESC
                LIMIT 1
            ) l ON TRUE
            LEFT JOIN public.quimica_sanguinea q ON q.id_sanguinea = l.quimica_sanguinea_id
            LEFT JOIN public.coproparasitologico cp ON cp.id_coproparasitologico = l.coproparasitologico_id
            LEFT JOIN LATERAL (
                SELECT jsonb_agg(jsonb_build_object('analisis', analisis, 'resultado', resultado) ORDER BY id) AS otros_analisis
                FROM public.laboratorio_otros_analisis
                WHERE laboratorio_id = l.id
            ) oa ON TRUE
            LEFT JOIN public.consultas_medicas c ON c.tramite_id = t.numero_carnet_sanitario
            LEFT JOIN public.examen_revision_general e ON e.id_examen = c.examen_revision_general_id
            WHERE t.paciente_id = p_id
            ORDER BY t.fecha_registro DESC, c.fecha_consulta DESC NULLS LAST, t.id DESC
        ) h
    ), '[]'::jsonb);

    RETURN jsonb_build_object(
        'paciente', v_paciente,
        'historial', v_historial
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_pacientes_register(
    p_token TEXT,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_ci_raw TEXT;
    v_identidad TEXT;
    v_complemento TEXT;
    v_ci_exp TEXT;
    v_nombres TEXT;
    v_apellidos TEXT;
    v_fecha_nac DATE;
    v_genero TEXT;
    v_ocupacion TEXT;
    v_tipo_tramite TEXT;
    v_numero_carnet TEXT;
    v_costo NUMERIC(10,2);
    v_costo_raw TEXT;
    v_existing_id INTEGER;
    v_paciente_id INTEGER;
    v_tramite RECORD;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin']);

    v_ci_raw := btrim(COALESCE(p_payload->>'ci', ''));
    v_identidad := upper(v_ci_raw);
    v_complemento := NULLIF(upper(btrim(COALESCE(p_payload->>'cedula_complemento', ''))), '');
    IF v_complemento IS NULL AND v_identidad ~ '^[0-9]+-[A-Z0-9]{1,5}$' THEN
        v_complemento := substring(v_identidad FROM '-([A-Z0-9]{1,5})$');
        v_identidad := split_part(v_identidad, '-', 1);
    END IF;

    v_ci_exp := upper(btrim(COALESCE(p_payload->>'ci_exp', '')));
    v_nombres := btrim(COALESCE(p_payload->>'nombres', ''));
    v_apellidos := btrim(COALESCE(p_payload->>'apellidos', ''));
    v_genero := btrim(COALESCE(p_payload->>'genero', ''));
    v_ocupacion := btrim(COALESCE(p_payload->>'ocupacion', ''));
    v_tipo_tramite := btrim(COALESCE(p_payload->>'tipo_tramite', ''));
    v_numero_carnet := upper(btrim(COALESCE(
        NULLIF(p_payload->>'numero_carnet_sanitario', ''),
        p_payload->>'numero_carnet_fisico',
        ''
    )));

    IF v_identidad = '' OR v_ci_exp = '' OR v_nombres = '' OR v_apellidos = ''
       OR NULLIF(btrim(COALESCE(p_payload->>'fecha_nacimiento', '')), '') IS NULL
       OR v_genero = '' OR v_ocupacion = '' OR v_tipo_tramite = '' THEN
        RAISE EXCEPTION 'ERR_400:Faltan campos obligatorios para el registro.';
    END IF;

    v_fecha_nac := (p_payload->>'fecha_nacimiento')::DATE;

    IF v_numero_carnet = '' THEN
        RAISE EXCEPTION 'ERR_400:El número de carnet sanitario es obligatorio.';
    END IF;
    IF length(v_numero_carnet) > 20 THEN
        RAISE EXCEPTION 'ERR_400:El número de carnet sanitario admite hasta 20 caracteres.';
    END IF;
    IF left(v_numero_carnet, 1) = '-' THEN
        RAISE EXCEPTION 'ERR_400:El número de carnet sanitario no puede ser negativo.';
    END IF;
    IF v_complemento IS NOT NULL AND length(v_complemento) > 5 THEN
        RAISE EXCEPTION 'ERR_400:El complemento de la cédula admite hasta 5 caracteres.';
    END IF;

    v_costo_raw := NULLIF(btrim(COALESCE(p_payload->>'costo_bs', '')), '');
    IF v_costo_raw IS NULL THEN
        v_costo := 30.00;
    ELSIF v_costo_raw ~ '^[0-9]+(\.[0-9]+)?$' THEN
        v_costo := v_costo_raw::NUMERIC(10,2);
    ELSE
        RAISE EXCEPTION 'ERR_400:El costo del trámite debe ser un número válido no negativo.';
    END IF;

    SELECT id INTO v_existing_id
    FROM public.pacientes
    WHERE cedula_identidad = v_identidad
      AND cedula_complemento IS NOT DISTINCT FROM v_complemento;

    IF FOUND THEN
        RAISE EXCEPTION 'ERR_400:El paciente con C.I. % ya se encuentra registrado. La renovación se realiza desde "Búsqueda de Pacientes".', v_ci_raw;
    END IF;

    INSERT INTO public.pacientes (
        cedula_identidad, cedula_complemento, ci_expedido, nombres, apellidos,
        fecha_nacimiento, genero, telefono, ocupacion, empresa_trabajo, mercado, foto_url
    ) VALUES (
        v_identidad, v_complemento, v_ci_exp, v_nombres, v_apellidos,
        v_fecha_nac, v_genero,
        NULLIF(btrim(COALESCE(p_payload->>'telefono', '')), ''),
        v_ocupacion,
        NULLIF(btrim(COALESCE(p_payload->>'empresa_trabajo', '')), ''),
        NULLIF(btrim(COALESCE(p_payload->>'mercado', '')), ''),
        NULLIF(btrim(COALESCE(p_payload->>'foto_url', '')), '')
    )
    RETURNING id INTO v_paciente_id;

    INSERT INTO public.tramites (numero_carnet_sanitario, paciente_id, tipo_tramite, estado, costo_bs)
    VALUES (v_numero_carnet, v_paciente_id, v_tipo_tramite, 'Pendiente Laboratorio', v_costo)
    RETURNING id, numero_carnet_sanitario, tipo_tramite, estado
    INTO v_tramite;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'REGISTRO_PACIENTE',
        format(
            'Registró paciente CI: %s%s e inició trámite de %s (N° %s)',
            v_identidad,
            CASE WHEN v_complemento IS NOT NULL THEN '-' || v_complemento ELSE '' END,
            v_tipo_tramite,
            v_numero_carnet
        )
    );

    RETURN jsonb_build_object(
        'message', 'Paciente registrado e inicio de trámite exitoso.',
        'pacienteId', v_paciente_id,
        'tramite', jsonb_build_object(
            'id', v_tramite.id,
            'numero_carnet_fisico', v_tramite.numero_carnet_sanitario,
            'tipo_tramite', v_tramite.tipo_tramite,
            'estado', v_tramite.estado
        )
    );
EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION 'ERR_400:Ya existe un registro con esos datos (cédula o número de carnet sanitario).';
    WHEN string_data_right_truncation THEN
        RAISE EXCEPTION 'ERR_400:Uno o más datos superan el límite de caracteres permitido.';
END;
$$;

CREATE OR REPLACE FUNCTION public.api_pacientes_open_tramite(
    p_token TEXT,
    p_id INTEGER,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_patient RECORD;
    v_active RECORD;
    v_tipo_tramite TEXT;
    v_numero_carnet TEXT;
    v_costo_raw TEXT;
    v_costo NUMERIC(10,2);
    v_created RECORD;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin']);

    v_tipo_tramite := COALESCE(NULLIF(btrim(COALESCE(p_payload->>'tipo_tramite', '')), ''), 'Renovación');
    v_numero_carnet := upper(btrim(COALESCE(
        NULLIF(p_payload->>'numero_carnet_sanitario', ''),
        p_payload->>'numero_carnet_fisico',
        ''
    )));

    IF v_numero_carnet = '' THEN
        RAISE EXCEPTION 'ERR_400:El número de carnet sanitario es obligatorio.';
    END IF;
    IF length(v_numero_carnet) > 20 THEN
        RAISE EXCEPTION 'ERR_400:El número de carnet sanitario admite hasta 20 caracteres.';
    END IF;
    IF left(v_numero_carnet, 1) = '-' THEN
        RAISE EXCEPTION 'ERR_400:El número de carnet sanitario no puede ser negativo.';
    END IF;

    v_costo_raw := NULLIF(btrim(COALESCE(p_payload->>'costo_bs', '')), '');
    IF v_costo_raw IS NULL THEN
        v_costo := 30.00;
    ELSIF v_costo_raw ~ '^[0-9]+(\.[0-9]+)?$' THEN
        v_costo := v_costo_raw::NUMERIC(10,2);
    ELSE
        RAISE EXCEPTION 'ERR_400:El costo del trámite debe ser un número válido no negativo.';
    END IF;

    SELECT CASE WHEN cedula_complemento IS NULL THEN cedula_identidad ELSE cedula_identidad || '-' || cedula_complemento END AS ci,
           nombres, apellidos
    INTO v_patient
    FROM public.pacientes
    WHERE id = p_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_404:Paciente no encontrado.';
    END IF;

    SELECT id, estado INTO v_active
    FROM public.tramites
    WHERE paciente_id = p_id
      AND estado IN ('Pendiente Laboratorio', 'Pendiente Medicina')
    LIMIT 1;

    IF FOUND THEN
        RAISE EXCEPTION 'ERR_400:El paciente ya tiene un trámite activo en estado: "%". Debe completarse antes de iniciar una nueva renovación.', v_active.estado;
    END IF;

    INSERT INTO public.tramites (numero_carnet_sanitario, paciente_id, tipo_tramite, estado, costo_bs)
    VALUES (v_numero_carnet, p_id, v_tipo_tramite, 'Pendiente Laboratorio', v_costo)
    RETURNING id, numero_carnet_sanitario, tipo_tramite, estado, costo_bs
    INTO v_created;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'RENOVACION_CARNET',
        format(
            'Inició trámite de %s para paciente %s %s (CI: %s, ID: %s, N°: %s)',
            v_tipo_tramite, v_patient.nombres, v_patient.apellidos, v_patient.ci, p_id, v_numero_carnet
        )
    );

    RETURN jsonb_build_object(
        'id', v_created.id,
        'numero_carnet_fisico', v_created.numero_carnet_sanitario,
        'tipo_tramite', v_created.tipo_tramite,
        'estado', v_created.estado,
        'costo_bs', v_created.costo_bs
    );
EXCEPTION
    WHEN unique_violation THEN
        RAISE EXCEPTION 'ERR_400:El número de carnet sanitario ya está registrado.';
    WHEN string_data_right_truncation THEN
        RAISE EXCEPTION 'ERR_400:Uno o más datos superan el límite de caracteres permitido.';
END;
$$;

-- ----------------------------------------------------------------------------
-- 7. RPCs DE ENTREGA FÍSICA DE CARNETS
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_entregas_list(
    p_token TEXT,
    p_estado TEXT DEFAULT 'pendiente',
    p_query TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_estado TEXT := lower(btrim(COALESCE(p_estado, 'pendiente')));
    v_query TEXT := left(btrim(COALESCE(p_query, '')), 100);
    v_items JSONB;
    v_pendientes INTEGER;
    v_entregados INTEGER;
BEGIN
    PERFORM public._api_require_session(p_token, ARRAY['admin']);

    IF v_estado NOT IN ('pendiente', 'entregado', 'todos') THEN
        RAISE EXCEPTION 'ERR_400:El filtro de entrega debe ser pendiente, entregado o todos.';
    END IF;

    v_items := COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'tramite_id', t.id,
                'numero_carnet_fisico', t.numero_carnet_sanitario,
                'codigo_carnet', t.codigo_carnet,
                'tipo_tramite', t.tipo_tramite,
                'fecha_emision', t.fecha_emision,
                'fecha_vencimiento', t.fecha_vencimiento,
                'estado_entrega', COALESCE(t.estado_entrega, 'Pendiente de entrega'),
                'fecha_entrega', t.fecha_entrega,
                'ci', CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END,
                'ci_exp', p.ci_expedido,
                'nombres', p.nombres,
                'apellidos', p.apellidos,
                'telefono', p.telefono,
                'entregado_por_nombre', u.nombre_completo
            ) AS row_json
            FROM public.tramites t
            JOIN public.pacientes p ON p.id = t.paciente_id
            LEFT JOIN public.usuarios u ON u.id = t.entregado_por
            WHERE t.estado = 'Aprobado'
              AND (
                  v_estado = 'todos'
                  OR (v_estado = 'pendiente' AND COALESCE(t.estado_entrega, 'Pendiente de entrega') = 'Pendiente de entrega')
                  OR (v_estado = 'entregado' AND t.estado_entrega = 'Entregado')
              )
              AND (
                  v_query = ''
                  OR CONCAT_WS(' ', p.nombres, p.apellidos) ILIKE '%' || v_query || '%'
                  OR p.nombres ILIKE '%' || v_query || '%'
                  OR p.apellidos ILIKE '%' || v_query || '%'
                  OR (CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END) ILIKE '%' || v_query || '%'
                  OR t.numero_carnet_sanitario ILIKE '%' || v_query || '%'
                  OR COALESCE(t.codigo_carnet, '') ILIKE '%' || v_query || '%'
              )
            ORDER BY
                CASE WHEN COALESCE(t.estado_entrega, 'Pendiente de entrega') = 'Pendiente de entrega' THEN 0 ELSE 1 END,
                CASE WHEN COALESCE(t.estado_entrega, 'Pendiente de entrega') = 'Pendiente de entrega' THEN t.fecha_emision END ASC NULLS LAST,
                t.fecha_entrega DESC NULLS LAST,
                t.id DESC
        ) q
    ), '[]'::jsonb);

    SELECT
        COUNT(*) FILTER (WHERE COALESCE(estado_entrega, 'Pendiente de entrega') = 'Pendiente de entrega')::int,
        COUNT(*) FILTER (WHERE estado_entrega = 'Entregado')::int
    INTO v_pendientes, v_entregados
    FROM public.tramites
    WHERE estado = 'Aprobado';

    RETURN jsonb_build_object(
        'items', v_items,
        'resumen', jsonb_build_object(
            'pendientes', COALESCE(v_pendientes, 0),
            'entregados', COALESCE(v_entregados, 0)
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_entregas_mark_delivered(
    p_token TEXT,
    p_tramite_id INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_tramite RECORD;
    v_entrega JSONB;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin']);

    IF p_tramite_id IS NULL OR p_tramite_id < 1 THEN
        RAISE EXCEPTION 'ERR_400:El identificador del trámite no es válido.';
    END IF;

    SELECT t.id, t.estado, t.estado_entrega, t.numero_carnet_sanitario, t.codigo_carnet,
           p.nombres, p.apellidos,
           CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END AS ci
    INTO v_tramite
    FROM public.tramites t
    JOIN public.pacientes p ON p.id = t.paciente_id
    WHERE t.id = p_tramite_id
    FOR UPDATE OF t;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_404:No se encontró el trámite indicado.';
    END IF;
    IF v_tramite.estado <> 'Aprobado' THEN
        RAISE EXCEPTION 'ERR_409:Solo se puede entregar un carnet aprobado por el área médica.';
    END IF;
    IF v_tramite.estado_entrega = 'Entregado' THEN
        RAISE EXCEPTION 'ERR_409:Este carnet ya figura como entregado.';
    END IF;

    UPDATE public.tramites
    SET estado_entrega = 'Entregado',
        fecha_entrega = CURRENT_TIMESTAMP,
        entregado_por = v_actor.usuario_id
    WHERE id = p_tramite_id AND estado = 'Aprobado';

    SELECT jsonb_build_object(
        'tramite_id', t.id,
        'numero_carnet_fisico', t.numero_carnet_sanitario,
        'codigo_carnet', t.codigo_carnet,
        'estado_entrega', t.estado_entrega,
        'fecha_entrega', t.fecha_entrega,
        'nombres', p.nombres,
        'apellidos', p.apellidos,
        'ci', CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END,
        'entregado_por_nombre', u.nombre_completo
    )
    INTO v_entrega
    FROM public.tramites t
    JOIN public.pacientes p ON p.id = t.paciente_id
    LEFT JOIN public.usuarios u ON u.id = t.entregado_por
    WHERE t.id = p_tramite_id;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'ENTREGA_CARNET',
        format(
            'Operador: %s. Registró entrega personal del carnet físico N° %s (código %s) a %s %s, CI: %s',
            v_actor.nombre_completo,
            v_tramite.numero_carnet_sanitario,
            COALESCE(v_tramite.codigo_carnet, 'sin código'),
            v_tramite.nombres,
            v_tramite.apellidos,
            v_tramite.ci
        )
    );

    RETURN jsonb_build_object(
        'message', 'Entrega del carnet registrada.',
        'entrega', v_entrega
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_entregas_undo_delivery(
    p_token TEXT,
    p_tramite_id INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_tramite RECORD;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin']);

    IF p_tramite_id IS NULL OR p_tramite_id < 1 THEN
        RAISE EXCEPTION 'ERR_400:El identificador del trámite no es válido.';
    END IF;

    SELECT t.id, t.estado, t.estado_entrega, t.fecha_entrega,
           t.numero_carnet_sanitario, t.codigo_carnet,
           p.nombres, p.apellidos,
           CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END AS ci,
           u.nombre_completo AS operador_anterior
    INTO v_tramite
    FROM public.tramites t
    JOIN public.pacientes p ON p.id = t.paciente_id
    LEFT JOIN public.usuarios u ON u.id = t.entregado_por
    WHERE t.id = p_tramite_id
    FOR UPDATE OF t;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_404:No se encontró el trámite indicado.';
    END IF;
    IF v_tramite.estado <> 'Aprobado' OR v_tramite.estado_entrega IS DISTINCT FROM 'Entregado' THEN
        RAISE EXCEPTION 'ERR_409:Solo se puede deshacer una entrega que figure como entregada.';
    END IF;

    UPDATE public.tramites
    SET estado_entrega = 'Pendiente de entrega',
        fecha_entrega = NULL,
        entregado_por = NULL
    WHERE id = p_tramite_id AND estado = 'Aprobado' AND estado_entrega = 'Entregado';

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'ANULAR_ENTREGA_CARNET',
        format(
            'Operador: %s. Revirtió por corrección la entrega del carnet físico N° %s (código %s) de %s %s, CI: %s. Registro anterior: %s; operador anterior: %s',
            v_actor.nombre_completo,
            v_tramite.numero_carnet_sanitario,
            COALESCE(v_tramite.codigo_carnet, 'sin código'),
            v_tramite.nombres,
            v_tramite.apellidos,
            v_tramite.ci,
            COALESCE(to_char(v_tramite.fecha_entrega AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'), 'sin fecha'),
            COALESCE(v_tramite.operador_anterior, 'no disponible')
        )
    );

    RETURN jsonb_build_object('message', 'La entrega se revirtió y el carnet volvió a pendientes.');
END;
$$;

-- ----------------------------------------------------------------------------
-- 8. RPCs DE LABORATORIO
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_laboratorios_pendientes(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    PERFORM public._api_require_session(p_token, ARRAY['admin', 'laboratorio']);

    RETURN COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'tramite_id', t.id,
                'tipo_tramite', t.tipo_tramite,
                'costo_bs', t.costo_bs,
                'fecha_inicio', t.fecha_inicio,
                'numero_carnet_fisico', t.numero_carnet_sanitario,
                'paciente_id', p.id,
                'ci', CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END,
                'ci_exp', p.ci_expedido,
                'nombres', p.nombres,
                'apellidos', p.apellidos,
                'telefono', p.telefono,
                'ocupacion', p.ocupacion,
                'empresa_trabajo', p.empresa_trabajo,
                'mercado', p.mercado,
                'foto_url', p.foto_url
            ) AS row_json
            FROM public.tramites t
            JOIN public.pacientes p ON p.id = t.paciente_id
            WHERE t.estado = 'Pendiente Laboratorio'
            ORDER BY t.fecha_inicio ASC, t.id ASC
        ) q
    ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_laboratorios_save(
    p_token TEXT,
    p_tramite_id INTEGER,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_q JSONB;
    v_c JSONB;
    v_vih JSONB;
    v_otros JSONB;
    v_vih_realizado BOOLEAN;
    v_vih_consentimiento BOOLEAN;
    v_vih_resultado TEXT;
    v_vih_mostrar BOOLEAN;
    v_vih_compat JSONB;
    v_glucosa_txt TEXT;
    v_urea_txt TEXT;
    v_creatinina_txt TEXT;
    v_glucosa NUMERIC(6,2);
    v_urea NUMERIC(6,2);
    v_creatinina NUMERIC(6,2);
    v_grupo TEXT;
    v_rh TEXT;
    v_aspecto TEXT;
    v_microscopico TEXT;
    v_moco BOOLEAN;
    v_sangre BOOLEAN;
    v_tramite RECORD;
    v_q_id INTEGER;
    v_c_id INTEGER;
    v_lab_id INTEGER;
    v_item JSONB;
    v_ci TEXT;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin', 'laboratorio']);

    v_q := p_payload->'quimica_sanguinea';
    v_c := p_payload->'coproparasitologico';
    v_vih := COALESCE(p_payload->'vih', '{}'::jsonb);
    v_otros := COALESCE(p_payload->'otros_analisis', '[]'::jsonb);

    IF v_q IS NULL OR jsonb_typeof(v_q) <> 'object' OR v_c IS NULL OR jsonb_typeof(v_c) <> 'object' THEN
        RAISE EXCEPTION 'ERR_400:Se deben proporcionar los resultados de química sanguínea y coproparasitológico.';
    END IF;
    IF jsonb_typeof(v_otros) <> 'array' THEN
        RAISE EXCEPTION 'ERR_400:otros_analisis debe ser un array.';
    END IF;

    FOR v_item IN SELECT * FROM jsonb_array_elements(v_otros)
    LOOP
        IF NULLIF(btrim(COALESCE(v_item->>'analisis', '')), '') IS NULL
           OR NULLIF(btrim(COALESCE(v_item->>'resultado', '')), '') IS NULL THEN
            RAISE EXCEPTION 'ERR_400:Cada análisis debe tener "analisis" y "resultado".';
        END IF;
    END LOOP;

    v_vih_realizado := jsonb_typeof(p_payload->'vih') = 'object'
        AND COALESCE((v_vih->>'realizado')::BOOLEAN, TRUE)
        AND COALESCE(v_vih->>'resultado', '') <> 'No Realizado';
    v_vih_consentimiento := COALESCE((v_vih->>'consentimiento')::BOOLEAN, FALSE);

    IF v_vih_realizado AND NOT v_vih_consentimiento THEN
        RAISE EXCEPTION 'ERR_400:Es obligatorio el consentimiento informado firmado para la prueba de VIH.';
    END IF;

    v_vih_resultado := CASE WHEN v_vih_realizado THEN COALESCE(NULLIF(v_vih->>'resultado', ''), 'No Reactivo') ELSE 'No Realizado' END;
    v_vih_mostrar := CASE WHEN v_vih ? 'mostrar_en_registro_medico' THEN COALESCE((v_vih->>'mostrar_en_registro_medico')::BOOLEAN, FALSE) ELSE v_vih_realizado END;
    v_vih_compat := jsonb_build_object(
        'realizado', v_vih_realizado,
        'resultado', v_vih_resultado,
        'consentimiento', v_vih_realizado AND v_vih_consentimiento,
        'mostrar_en_registro_medico', v_vih_mostrar
    );

    v_glucosa_txt := NULLIF(btrim(COALESCE(v_q->>'glucosa', '')), '');
    v_urea_txt := NULLIF(btrim(COALESCE(v_q->>'urea', '')), '');
    v_creatinina_txt := NULLIF(btrim(COALESCE(v_q->>'creatinina', '')), '');

    IF (v_glucosa_txt IS NOT NULL AND v_glucosa_txt !~ '^-?[0-9]+(\.[0-9]+)?$')
       OR (v_urea_txt IS NOT NULL AND v_urea_txt !~ '^-?[0-9]+(\.[0-9]+)?$')
       OR (v_creatinina_txt IS NOT NULL AND v_creatinina_txt !~ '^-?[0-9]+(\.[0-9]+)?$') THEN
        RAISE EXCEPTION 'ERR_400:Los resultados numéricos de química sanguínea deben ser válidos.';
    END IF;

    v_glucosa := v_glucosa_txt::NUMERIC(6,2);
    v_urea := v_urea_txt::NUMERIC(6,2);
    v_creatinina := v_creatinina_txt::NUMERIC(6,2);

    v_grupo := NULLIF(upper(btrim(COALESCE(v_q->>'grupo_sanguineo', ''))), '');
    v_rh := NULLIF(btrim(COALESCE(v_q->>'factor_rh', '')), '');
    IF v_grupo IS NOT NULL AND v_grupo NOT IN ('A', 'B', 'AB', 'O') THEN
        RAISE EXCEPTION 'ERR_400:Grupo sanguíneo no válido.';
    END IF;
    IF v_rh IS NOT NULL AND v_rh NOT IN ('+', '-') THEN
        RAISE EXCEPTION 'ERR_400:Factor Rh no válido.';
    END IF;

    v_aspecto := NULLIF(btrim(COALESCE(v_c->>'aspecto', '')), '');
    IF v_aspecto IS NOT NULL AND length(v_aspecto) > 50 THEN
        RAISE EXCEPTION 'ERR_400:El aspecto coproparasitológico admite hasta 50 caracteres.';
    END IF;
    v_microscopico := NULLIF(btrim(COALESCE(
        NULLIF(v_c->>'examen_microscopico_directo', ''),
        NULLIF(v_c->>'examen_microscopico', ''),
        v_c->>'parasito',
        ''
    )), '');
    v_moco := public._api_nullable_boolean(v_c->>'moco');
    v_sangre := public._api_nullable_boolean(COALESCE(v_c->>'sangre_macroscopica', v_c->>'sangre'));

    SELECT id, estado, paciente_id, numero_carnet_sanitario
    INTO v_tramite
    FROM public.tramites
    WHERE id = p_tramite_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_404:Trámite no encontrado.';
    END IF;
    IF v_tramite.estado <> 'Pendiente Laboratorio' THEN
        RAISE EXCEPTION 'ERR_400:Este trámite ya no se encuentra en cola de laboratorio.';
    END IF;

    INSERT INTO public.quimica_sanguinea (glucosa, urea, creatinina, grupo_sanguineo, factor_rh)
    VALUES (v_glucosa, v_urea, v_creatinina, v_grupo, v_rh)
    RETURNING id_sanguinea INTO v_q_id;

    INSERT INTO public.coproparasitologico (aspecto, moco, sangre_macroscopica, examen_microscopico_directo)
    VALUES (v_aspecto, v_moco, v_sangre, v_microscopico)
    RETURNING id_coproparasitologico INTO v_c_id;

    INSERT INTO public.laboratorios (
        tramite_id, quimica_sanguinea_id, coproparasitologico_id, vih_resultado,
        operador_id, observaciones, vih_realizado, vih_consentimiento,
        vih_mostrar_en_registro_medico, datos_compatibilidad
    ) VALUES (
        v_tramite.numero_carnet_sanitario, v_q_id, v_c_id, v_vih_resultado,
        v_actor.usuario_id,
        NULLIF(p_payload->>'observaciones', ''),
        v_vih_realizado,
        v_vih_realizado AND v_vih_consentimiento,
        v_vih_mostrar,
        jsonb_build_object(
            'quimica_sanguinea', v_q,
            'coproparasitologico', v_c,
            'vih', v_vih_compat
        )
    )
    RETURNING id INTO v_lab_id;

    FOR v_item IN SELECT * FROM jsonb_array_elements(v_otros)
    LOOP
        INSERT INTO public.laboratorio_otros_analisis (laboratorio_id, analisis, resultado)
        VALUES (v_lab_id, btrim(v_item->>'analisis'), btrim(v_item->>'resultado'));
    END LOOP;

    UPDATE public.tramites SET estado = 'Pendiente Medicina' WHERE id = v_tramite.id;

    SELECT CASE WHEN cedula_complemento IS NULL THEN cedula_identidad ELSE cedula_identidad || '-' || cedula_complemento END
    INTO v_ci
    FROM public.pacientes
    WHERE id = v_tramite.paciente_id;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        'REGISTRO_LABORATORIO',
        format('Registró exámenes de laboratorio para trámite %s del paciente CI: %s', v_tramite.numero_carnet_sanitario, v_ci)
    );

    RETURN jsonb_build_object('message', 'Resultados de laboratorio registrados. Trámite derivado al área médica.');
END;
$$;

-- ----------------------------------------------------------------------------
-- 9. RPCs DE CONSULTA MÉDICA
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_consultas_pendientes(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    PERFORM public._api_require_session(p_token, ARRAY['admin', 'medico']);

    RETURN COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'tramite_id', t.id,
                'tipo_tramite', t.tipo_tramite,
                'costo_bs', t.costo_bs,
                'fecha_inicio', t.fecha_inicio,
                'numero_carnet_fisico', t.numero_carnet_sanitario,
                'codigo_carnet', t.codigo_carnet,
                'paciente_id', p.id,
                'ci', CASE WHEN p.cedula_complemento IS NULL THEN p.cedula_identidad ELSE p.cedula_identidad || '-' || p.cedula_complemento END,
                'ci_exp', p.ci_expedido,
                'nombres', p.nombres,
                'apellidos', p.apellidos,
                'telefono', p.telefono,
                'ocupacion', p.ocupacion,
                'empresa_trabajo', p.empresa_trabajo,
                'mercado', p.mercado,
                'foto_url', p.foto_url,
                'fecha_nacimiento', p.fecha_nacimiento,
                'genero', p.genero,
                'lab_id', l.id,
                'quimica_sanguinea', COALESCE(
                    l.datos_compatibilidad->'quimica_sanguinea',
                    jsonb_build_object(
                        'glucosa', q.glucosa, 'urea', q.urea, 'creatinina', q.creatinina,
                        'grupo_sanguineo', q.grupo_sanguineo, 'factor_rh', q.factor_rh
                    )
                ),
                'coproparasitologico', COALESCE(
                    l.datos_compatibilidad->'coproparasitologico',
                    jsonb_build_object(
                        'aspecto', cp.aspecto, 'moco', cp.moco, 'sangre_macroscopica', cp.sangre_macroscopica,
                        'examen_microscopico', cp.examen_microscopico_directo, 'parasito', cp.examen_microscopico_directo
                    )
                ),
                'vih', COALESCE(
                    l.datos_compatibilidad->'vih',
                    jsonb_build_object(
                        'realizado', l.vih_realizado, 'resultado', l.vih_resultado,
                        'consentimiento', l.vih_consentimiento,
                        'mostrar_en_registro_medico', l.vih_mostrar_en_registro_medico
                    )
                ),
                'lab_observaciones', l.observaciones,
                'lab_fecha', l.fecha_registro,
                'otros_analisis', COALESCE(oa.otros_analisis, '[]'::jsonb)
            ) AS row_json
            FROM public.tramites t
            JOIN public.pacientes p ON p.id = t.paciente_id
            JOIN LATERAL (
                SELECT * FROM public.laboratorios
                WHERE tramite_id = t.numero_carnet_sanitario
                ORDER BY fecha_registro DESC, id DESC
                LIMIT 1
            ) l ON TRUE
            LEFT JOIN public.quimica_sanguinea q ON q.id_sanguinea = l.quimica_sanguinea_id
            LEFT JOIN public.coproparasitologico cp ON cp.id_coproparasitologico = l.coproparasitologico_id
            LEFT JOIN LATERAL (
                SELECT jsonb_agg(jsonb_build_object('analisis', analisis, 'resultado', resultado) ORDER BY id) AS otros_analisis
                FROM public.laboratorio_otros_analisis
                WHERE laboratorio_id = l.id
            ) oa ON TRUE
            WHERE t.estado = 'Pendiente Medicina'
            ORDER BY t.fecha_inicio ASC, t.id ASC
        ) q
    ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_consultas_save(
    p_token TEXT,
    p_tramite_id INTEGER,
    p_payload JSONB
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_actor RECORD;
    v_revision JSONB;
    v_old JSONB;
    v_aprobado BOOLEAN;
    v_firma TEXT;
    v_peso_txt TEXT;
    v_altura_txt TEXT;
    v_temp_txt TEXT;
    v_pulso_txt TEXT;
    v_peso NUMERIC(5,2);
    v_altura NUMERIC(4,2);
    v_temp NUMERIC(4,1);
    v_pulso INTEGER;
    v_presion TEXT;
    v_tramite RECORD;
    v_examen_id INTEGER;
    v_estado_final TEXT;
    v_codigo_carnet TEXT := NULL;
    v_fecha_emision DATE := NULL;
    v_fecha_vencimiento DATE := NULL;
    v_year INTEGER;
    v_count INTEGER;
    v_ci TEXT;
BEGIN
    SELECT * INTO v_actor FROM public._api_require_session(p_token, ARRAY['admin', 'medico']);

    IF jsonb_typeof(p_payload->'aprobado') IS DISTINCT FROM 'boolean' THEN
        RAISE EXCEPTION 'ERR_400:Selecciona si el trámite está aprobado o rechazado.';
    END IF;
    v_aprobado := (p_payload->>'aprobado')::BOOLEAN;

    IF p_payload->'revision_general' IS NOT NULL AND jsonb_typeof(p_payload->'revision_general') = 'object' THEN
        v_revision := p_payload->'revision_general';
    ELSIF p_payload->'examen_fisico' IS NOT NULL AND jsonb_typeof(p_payload->'examen_fisico') = 'object' THEN
        v_old := p_payload->'examen_fisico';
        v_revision := jsonb_build_object(
            'evaluacion_dermica', v_old->>'piel',
            'evaluacion_respiratoria', v_old->>'respiratorio',
            'evaluacion_cardiovascular', v_old->>'cardiovascular',
            'evaluacion_gastrointestinal', v_old->>'otros'
        );
    ELSE
        RAISE EXCEPTION 'ERR_400:No se recibió la Revisión General.';
    END IF;

    v_firma := btrim(COALESCE(NULLIF(p_payload->>'firma_medico', ''), v_actor.nombre_completo, ''));
    IF v_firma = '' THEN
        RAISE EXCEPTION 'ERR_400:No se pudo identificar al médico que registra la consulta.';
    END IF;

    v_peso_txt := NULLIF(btrim(COALESCE(v_revision->>'peso', '')), '');
    v_altura_txt := NULLIF(btrim(COALESCE(v_revision->>'altura', '')), '');
    v_temp_txt := NULLIF(btrim(COALESCE(v_revision->>'temperatura', '')), '');
    v_pulso_txt := NULLIF(btrim(COALESCE(v_revision->>'pulso', '')), '');

    IF (v_peso_txt IS NOT NULL AND v_peso_txt !~ '^-?[0-9]+(\.[0-9]+)?$')
       OR (v_altura_txt IS NOT NULL AND v_altura_txt !~ '^-?[0-9]+(\.[0-9]+)?$')
       OR (v_temp_txt IS NOT NULL AND v_temp_txt !~ '^-?[0-9]+(\.[0-9]+)?$')
       OR (v_pulso_txt IS NOT NULL AND v_pulso_txt !~ '^-?[0-9]+$') THEN
        RAISE EXCEPTION 'ERR_400:Peso, altura, temperatura y pulso deben ser valores numéricos válidos.';
    END IF;

    v_peso := v_peso_txt::NUMERIC;
    v_altura := v_altura_txt::NUMERIC;
    v_temp := v_temp_txt::NUMERIC;
    v_pulso := v_pulso_txt::INTEGER;

    IF (v_peso IS NOT NULL AND (v_peso < 0 OR v_peso > 999.99))
       OR (v_altura IS NOT NULL AND (v_altura < 0 OR v_altura > 99.99))
       OR (v_temp IS NOT NULL AND (v_temp < 0 OR v_temp > 999.9))
       OR (v_pulso IS NOT NULL AND v_pulso < 0) THEN
        RAISE EXCEPTION 'ERR_400:Uno de los valores de revisión general está fuera de rango.';
    END IF;

    v_presion := NULLIF(btrim(COALESCE(v_revision->>'presion', '')), '');
    IF v_presion IS NOT NULL AND length(v_presion) > 10 THEN
        RAISE EXCEPTION 'ERR_400:La presión admite hasta 10 caracteres.';
    END IF;

    SELECT id, estado, paciente_id, numero_carnet_sanitario
    INTO v_tramite
    FROM public.tramites
    WHERE id = p_tramite_id
    FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'ERR_404:Trámite no encontrado.';
    END IF;
    IF v_tramite.estado <> 'Pendiente Medicina' THEN
        RAISE EXCEPTION 'ERR_400:Este trámite ya no se encuentra en cola médica.';
    END IF;

    INSERT INTO public.examen_revision_general (
        evaluacion_dermica, evaluacion_respiratoria, evaluacion_cardiovascular,
        evaluacion_gastrointestinal, peso, altura, presion, temperatura, pulso
    ) VALUES (
        NULLIF(v_revision->>'evaluacion_dermica', ''),
        NULLIF(v_revision->>'evaluacion_respiratoria', ''),
        NULLIF(v_revision->>'evaluacion_cardiovascular', ''),
        NULLIF(v_revision->>'evaluacion_gastrointestinal', ''),
        v_peso, v_altura, v_presion, v_temp, v_pulso
    )
    RETURNING id_examen INTO v_examen_id;

    INSERT INTO public.consultas_medicas (
        tramite_id, medico_id, examen_revision_general_id,
        antecedentes_patologicos, diagnostico, aprobado, firma_medico
    ) VALUES (
        v_tramite.numero_carnet_sanitario,
        v_actor.usuario_id,
        v_examen_id,
        NULLIF(p_payload->>'antecedentes_patologicos', ''),
        NULLIF(p_payload->>'diagnostico', ''),
        v_aprobado,
        v_firma
    );

    v_estado_final := CASE WHEN v_aprobado THEN 'Aprobado' ELSE 'Rechazado' END;

    IF v_aprobado THEN
        v_fecha_emision := CURRENT_DATE;
        v_fecha_vencimiento := (CURRENT_DATE + INTERVAL '1 year')::DATE;
        v_year := EXTRACT(YEAR FROM CURRENT_DATE)::INTEGER;

        PERFORM pg_advisory_xact_lock(hashtext('carnet-code:' || v_year::TEXT));

        SELECT COUNT(*)::INTEGER INTO v_count
        FROM public.tramites
        WHERE estado = 'Aprobado' AND EXTRACT(YEAR FROM fecha_emision) = v_year;

        v_codigo_carnet := format('CS-%s-%s', v_year, lpad((v_count + 1)::TEXT, 4, '0'));

        UPDATE public.tramites
        SET estado = v_estado_final,
            codigo_carnet = v_codigo_carnet,
            fecha_emision = v_fecha_emision,
            fecha_vencimiento = v_fecha_vencimiento,
            estado_entrega = 'Pendiente de entrega'
        WHERE id = v_tramite.id;
    ELSE
        UPDATE public.tramites
        SET estado = v_estado_final
        WHERE id = v_tramite.id;
    END IF;

    SELECT CASE WHEN cedula_complemento IS NULL THEN cedula_identidad ELSE cedula_identidad || '-' || cedula_complemento END
    INTO v_ci
    FROM public.pacientes
    WHERE id = v_tramite.paciente_id;

    PERFORM public._api_log_auditoria(
        v_actor.usuario_id,
        CASE WHEN v_aprobado THEN 'APROBACION_CARNET' ELSE 'RECHAZO_CARNET' END,
        format(
            '%s trámite %s del paciente CI: %s%s',
            CASE WHEN v_aprobado THEN 'Aprobó' ELSE 'Rechazó' END,
            v_tramite.numero_carnet_sanitario,
            v_ci,
            CASE WHEN v_aprobado THEN '. Carnet generado: ' || v_codigo_carnet ELSE '' END
        )
    );

    RETURN jsonb_build_object(
        'message', CASE WHEN v_aprobado THEN 'Trámite aprobado con éxito. Carnet emitido: ' || v_codigo_carnet ELSE 'Trámite rechazado.' END,
        'estado', v_estado_final,
        'codigo_carnet', v_codigo_carnet,
        'numero_carnet_fisico', v_tramite.numero_carnet_sanitario,
        'fecha_emision', v_fecha_emision,
        'fecha_vencimiento', v_fecha_vencimiento
    );
END;
$$;

-- ----------------------------------------------------------------------------
-- 10. RPCs DE ESTADÍSTICAS Y REPORTES
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.api_estadisticas_resumen(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_total_pacientes INTEGER;
    v_pendientes_lab INTEGER;
    v_pendientes_med INTEGER;
    v_carnets_activos INTEGER;
BEGIN
    PERFORM public._api_require_session(p_token);

    SELECT COUNT(*)::INTEGER INTO v_total_pacientes FROM public.pacientes;
    SELECT COUNT(*)::INTEGER INTO v_pendientes_lab FROM public.tramites WHERE estado = 'Pendiente Laboratorio';
    SELECT COUNT(*)::INTEGER INTO v_pendientes_med FROM public.tramites WHERE estado = 'Pendiente Medicina';
    SELECT COUNT(*)::INTEGER INTO v_carnets_activos FROM public.tramites WHERE estado = 'Aprobado' AND fecha_vencimiento > CURRENT_DATE;

    RETURN jsonb_build_object(
        'total_pacientes', v_total_pacientes,
        'pendientes_laboratorio', v_pendientes_lab,
        'pendientes_medicina', v_pendientes_med,
        'carnets_activos', v_carnets_activos
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_estadisticas_mensuales(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    PERFORM public._api_require_session(p_token);

    RETURN COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object('mes', mes, 'cantidad', cantidad::TEXT) AS row_json
            FROM (
                SELECT TO_CHAR(fecha_emision, 'YYYY-MM') AS mes, COUNT(*) AS cantidad
                FROM public.tramites
                WHERE estado = 'Aprobado' AND fecha_emision >= CURRENT_DATE - INTERVAL '1 year'
                GROUP BY mes
                ORDER BY mes ASC
            ) s
        ) q
    ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_estadisticas_lab_resumen(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_copro RECORD;
    v_vih RECORD;
BEGIN
    PERFORM public._api_require_session(p_token);

    SELECT
        COUNT(*) FILTER (WHERE resultado IS NOT NULL AND resultado ~* '(negativo|no se observan)')::INTEGER AS negativos,
        COUNT(*) FILTER (WHERE resultado IS NOT NULL AND resultado !~* '(negativo|no se observan)')::INTEGER AS positivos,
        COUNT(*) FILTER (WHERE resultado IS NOT NULL)::INTEGER AS total
    INTO v_copro
    FROM (
        SELECT COALESCE(
            l.datos_compatibilidad#>>'{coproparasitologico,parasito}',
            l.datos_compatibilidad#>>'{coproparasitologico,examen_microscopico}',
            cp.examen_microscopico_directo
        ) AS resultado
        FROM public.laboratorios l
        LEFT JOIN public.coproparasitologico cp ON cp.id_coproparasitologico = l.coproparasitologico_id
    ) resultados;

    SELECT
        COUNT(*) FILTER (WHERE resultado = 'No Reactivo')::INTEGER AS no_reactivos,
        COUNT(*) FILTER (WHERE resultado = 'Reactivo')::INTEGER AS reactivos,
        COUNT(*) FILTER (WHERE resultado IN ('No Reactivo', 'Reactivo'))::INTEGER AS total
    INTO v_vih
    FROM (
        SELECT COALESCE(l.vih_resultado, l.datos_compatibilidad#>>'{vih,resultado}') AS resultado
        FROM public.laboratorios l
    ) resultados;

    RETURN jsonb_build_object(
        'coproparasitologico', jsonb_build_object(
            'negativos', COALESCE(v_copro.negativos, 0),
            'positivos', COALESCE(v_copro.positivos, 0),
            'total', COALESCE(v_copro.total, 0)
        ),
        'vih', jsonb_build_object(
            'negativos', COALESCE(v_vih.no_reactivos, 0),
            'positivos', COALESCE(v_vih.reactivos, 0),
            'total', COALESCE(v_vih.total, 0)
        )
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_estadisticas_diagnosticos(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    PERFORM public._api_require_session(p_token, ARRAY['admin']);

    RETURN COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'diagnostico', TRIM(diagnostico),
                'cantidad', COUNT(*)::INTEGER,
                'aprobados', COUNT(*) FILTER (WHERE aprobado = TRUE)::INTEGER,
                'rechazados', COUNT(*) FILTER (WHERE aprobado = FALSE)::INTEGER
            ) AS row_json
            FROM public.consultas_medicas
            WHERE diagnostico IS NOT NULL AND TRIM(diagnostico) <> ''
            GROUP BY TRIM(diagnostico)
            ORDER BY COUNT(*) DESC, TRIM(diagnostico) ASC
            LIMIT 8
        ) q
    ), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_estadisticas_rubros_mercados(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_ocupaciones JSONB;
    v_mercados JSONB;
BEGIN
    PERFORM public._api_require_session(p_token);

    v_ocupaciones := COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object('ocupacion', ocupacion, 'cantidad', COUNT(*)::TEXT) AS row_json
            FROM public.pacientes
            GROUP BY ocupacion
            ORDER BY COUNT(*) DESC
            LIMIT 10
        ) q
    ), '[]'::jsonb);

    v_mercados := COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object('mercado', mercado, 'cantidad', COUNT(*)::TEXT) AS row_json
            FROM public.pacientes
            WHERE mercado IS NOT NULL AND mercado <> ''
            GROUP BY mercado
            ORDER BY COUNT(*) DESC
            LIMIT 10
        ) q
    ), '[]'::jsonb);

    RETURN jsonb_build_object('ocupaciones', v_ocupaciones, 'mercados', v_mercados);
END;
$$;

CREATE OR REPLACE FUNCTION public.api_estadisticas_formulario303(
    p_token TEXT,
    p_mes TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
DECLARE
    v_month TEXT := COALESCE(NULLIF(btrim(COALESCE(p_mes, '')), ''), TO_CHAR(CURRENT_DATE, 'YYYY-MM'));
    v_stats RECORD;
    v_parasitos JSONB;
    v_rubros JSONB;
BEGIN
    PERFORM public._api_require_session(p_token);

    IF v_month !~ '^\d{4}-(0[1-9]|1[0-2])$' THEN
        RAISE EXCEPTION 'ERR_400:El mes debe tener formato YYYY-MM.';
    END IF;

    SELECT
        COUNT(t.id)::INTEGER AS total_evaluados,
        COUNT(*) FILTER (WHERE t.estado = 'Aprobado')::INTEGER AS total_aprobados,
        COUNT(*) FILTER (WHERE t.estado = 'Rechazado')::INTEGER AS total_rechazados,
        COUNT(*) FILTER (WHERE l.copro_resultado IS NOT NULL AND l.copro_resultado !~* '(negativo|no se observan)')::INTEGER AS total_copro_positivos,
        COUNT(*) FILTER (WHERE l.vih_resultado = 'Reactivo')::INTEGER AS total_vih_positivos
    INTO v_stats
    FROM public.tramites t
    LEFT JOIN LATERAL (
        SELECT
            COALESCE(
                l.datos_compatibilidad#>>'{coproparasitologico,parasito}',
                l.datos_compatibilidad#>>'{coproparasitologico,examen_microscopico}',
                cp.examen_microscopico_directo
            ) AS copro_resultado,
            COALESCE(l.vih_resultado, l.datos_compatibilidad#>>'{vih,resultado}') AS vih_resultado
        FROM public.laboratorios l
        LEFT JOIN public.coproparasitologico cp ON cp.id_coproparasitologico = l.coproparasitologico_id
        WHERE l.tramite_id = t.numero_carnet_sanitario
        ORDER BY l.fecha_registro DESC, l.id DESC
        LIMIT 1
    ) l ON TRUE
    WHERE TO_CHAR(t.fecha_registro, 'YYYY-MM') = v_month;

    v_parasitos := COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object('parasito', resultado, 'cantidad', COUNT(*)::TEXT) AS row_json
            FROM (
                SELECT COALESCE(
                    l.datos_compatibilidad#>>'{coproparasitologico,parasito}',
                    l.datos_compatibilidad#>>'{coproparasitologico,examen_microscopico}',
                    cp.examen_microscopico_directo
                ) AS resultado
                FROM public.tramites t
                JOIN LATERAL (
                    SELECT * FROM public.laboratorios
                    WHERE tramite_id = t.numero_carnet_sanitario
                    ORDER BY fecha_registro DESC, id DESC
                    LIMIT 1
                ) l ON TRUE
                LEFT JOIN public.coproparasitologico cp ON cp.id_coproparasitologico = l.coproparasitologico_id
                WHERE TO_CHAR(t.fecha_registro, 'YYYY-MM') = v_month
            ) detalle
            WHERE resultado IS NOT NULL AND resultado !~* '(negativo|no se observan)'
            GROUP BY resultado
            ORDER BY COUNT(*) DESC
        ) q
    ), '[]'::jsonb);

    v_rubros := COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'ocupacion', p.ocupacion,
                'total', COUNT(t.id)::TEXT,
                'aprobados', COUNT(*) FILTER (WHERE t.estado = 'Aprobado')::TEXT,
                'rechazados', COUNT(*) FILTER (WHERE t.estado = 'Rechazado')::TEXT
            ) AS row_json
            FROM public.tramites t
            JOIN public.pacientes p ON p.id = t.paciente_id
            WHERE TO_CHAR(t.fecha_registro, 'YYYY-MM') = v_month
            GROUP BY p.ocupacion
            ORDER BY COUNT(t.id) DESC
        ) q
    ), '[]'::jsonb);

    RETURN jsonb_build_object(
        'mes', v_month,
        'resumen', jsonb_build_object(
            'total_evaluados', COALESCE(v_stats.total_evaluados, 0),
            'total_aprobados', COALESCE(v_stats.total_aprobados, 0),
            'total_rechazados', COALESCE(v_stats.total_rechazados, 0),
            'total_copro_positivos', COALESCE(v_stats.total_copro_positivos, 0),
            'total_vih_positivos', COALESCE(v_stats.total_vih_positivos, 0)
        ),
        'parasitos', v_parasitos,
        'rubros', v_rubros
    );
END;
$$;

CREATE OR REPLACE FUNCTION public.api_estadisticas_auditoria(p_token TEXT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, extensions
AS $$
BEGIN
    PERFORM public._api_require_session(p_token, ARRAY['admin']);

    RETURN COALESCE((
        SELECT jsonb_agg(row_json)
        FROM (
            SELECT jsonb_build_object(
                'id', l.id,
                'accion', l.accion,
                'detalles', l.detalles,
                'ip_address', l.ip_address,
                'fecha', l.fecha_registro,
                'username', u.nombre_usuario,
                'nombre_completo', u.nombre_completo,
                'rol', u.rol
            ) AS row_json
            FROM public.logs_auditoria l
            LEFT JOIN public.usuarios u ON l.usuario_id = u.id
            ORDER BY l.fecha_registro DESC
            LIMIT 200
        ) q
    ), '[]'::jsonb);
END;
$$;

-- ----------------------------------------------------------------------------
-- 11. PERMISOS DE EJECUCIÓN PARA RPCs (A TRAVÉS DE LA CLAVE PÚBLICA)
-- ----------------------------------------------------------------------------
GRANT USAGE ON SCHEMA public TO anon, authenticated;

GRANT EXECUTE ON FUNCTION
    public.api_auth_login(TEXT, TEXT),
    public.api_auth_me(TEXT),
    public.api_auth_logout(TEXT),
    public.api_auth_users_list(TEXT),
    public.api_auth_users_create(TEXT, TEXT, TEXT, TEXT, TEXT),
    public.api_auth_users_update(TEXT, INTEGER, TEXT, TEXT, TEXT),
    public.api_auth_users_toggle(TEXT, INTEGER),
    public.api_auth_users_delete(TEXT, INTEGER),
    public.api_pacientes_list(TEXT, TEXT, TEXT, TEXT, TEXT),
    public.api_pacientes_aprobados(TEXT),
    public.api_pacientes_get(TEXT, INTEGER),
    public.api_pacientes_register(TEXT, JSONB),
    public.api_pacientes_open_tramite(TEXT, INTEGER, JSONB),
    public.api_entregas_list(TEXT, TEXT, TEXT),
    public.api_entregas_mark_delivered(TEXT, INTEGER),
    public.api_entregas_undo_delivery(TEXT, INTEGER),
    public.api_laboratorios_pendientes(TEXT),
    public.api_laboratorios_save(TEXT, INTEGER, JSONB),
    public.api_consultas_pendientes(TEXT),
    public.api_consultas_save(TEXT, INTEGER, JSONB),
    public.api_estadisticas_resumen(TEXT),
    public.api_estadisticas_mensuales(TEXT),
    public.api_estadisticas_lab_resumen(TEXT),
    public.api_estadisticas_diagnosticos(TEXT),
    public.api_estadisticas_rubros_mercados(TEXT),
    public.api_estadisticas_formulario303(TEXT, TEXT),
    public.api_estadisticas_auditoria(TEXT)
TO anon, authenticated;

-- ----------------------------------------------------------------------------
-- 12. MIGRACIONES Y USUARIOS SEMILLA
-- ----------------------------------------------------------------------------
INSERT INTO public.schema_migrations (version)
VALUES
    ('002_allow_null_legacy_exam'),
    ('003_entrega_carnets'),
    ('004_entrega_usuario_set_null')
ON CONFLICT (version) DO NOTHING;

INSERT INTO public.usuarios (nombre_usuario, password_hash, nombre_completo, rol, activo)
VALUES
    ('admin', '$2a$10$FEtS8/m5lvIa1sST.mbRvOXr0J/CzrOd20zABkJ05bnZDWyNh8GeK', 'Administrador Central', 'admin', TRUE),
    ('lab', '$2a$10$BcU0P0O0Swz8BHADLtrqf.YXxx/EKUScgglIT.fIwZj6p6FGNZ.36', 'Bioquímica Laboratorio', 'laboratorio', TRUE),
    ('medico', '$2a$10$NF8llZG/kEHf9TY08lWlMOJT.sfvyeX3skHlnnPLLcaQU4CWFPRwm', 'Médico Evaluador', 'medico', TRUE)
ON CONFLICT (nombre_usuario) DO NOTHING;

COMMIT;

NOTIFY pgrst, 'reload schema';
