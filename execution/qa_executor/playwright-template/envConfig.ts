import * as dotenv from 'dotenv';
import * as fs from 'fs';
import * as path from 'path';

/**
 * Cargador multi-proyecto de credenciales y configuración QA SIPECOM.
 * Evolución de utils/config.ts de agente_QA_TesterDuragas para soportar
 * qa-env.<CODIGO_PROYECTO>.env o .env sin quemar secretos en código.
 */
export function loadProjectEnv(projectCode?: string, explicitEnvPath?: string): string {
  const candidates = [
    explicitEnvPath,
    projectCode ? path.resolve(process.cwd(), `qa-env.${projectCode}.env`) : undefined,
    path.resolve(process.cwd(), '.env'),
  ].filter((p): p is string => Boolean(p));

  const found = candidates.find((p) => fs.existsSync(p));
  if (!found) {
    throw new Error(
      `No se encontró el archivo de credenciales/entorno (${candidates.join(' o ')}). ` +
      `Copia execution/qa_executor/qa-env.template.env y rellena las variables localmente.`
    );
  }
  dotenv.config({ path: found, override: true });
  return found;
}

function required(name: string): string {
  const v = process.env[name];
  if (!v || v.trim() === '') {
    throw new Error(`Falta la variable obligatoria "${name}" en el archivo de credenciales del proyecto.`);
  }
  return v.trim();
}

function optional(name: string, fallback = ''): string {
  const v = process.env[name];
  return v && v.trim() !== '' ? v.trim() : fallback;
}

export interface ServiceDef {
  name: string;
  role: string;
}

export const projectQaConfig = {
  project: {
    code: () => required('PROJECT_CODE'),
    clientName: () => optional('CLIENT_NAME', required('PROJECT_CODE')),
    appName: () => optional('APP_NAME', required('PROJECT_CODE')),
    environment: () => optional('ENVIRONMENT', 'QA'),
    testScope: () => optional('TEST_SCOPE', 'Pruebas de Aceptación QA'),
    reportVersion: () => optional('REPORT_VERSION', '1.0'),
    analystName: () => optional('QA_ANALYST_NAME', 'Analista QA SIPECOM'),
    analystRole: () => optional('QA_ANALYST_ROLE', 'Analista QA'),
    reviewerName: () => optional('QA_REVIEWER_NAME', 'Líder QA SIPECOM'),
    reviewerRole: () => optional('QA_REVIEWER_ROLE', 'Líder QA'),
    brainApiUrl: () => optional('BRAIN_API_URL', 'http://C50QWFRESE1MEDI:5180'),
  },
  portal: {
    baseUrl: () => required('PORTAL_BASE_URL'),
    loginUrl: () => optional('PORTAL_LOGIN_URL', required('PORTAL_BASE_URL')),
    authMode: () => optional('PORTAL_AUTH_MODE', 'FORM'),
    user: () => required('PORTAL_USER'),
    pass: () => required('PORTAL_PASS'),
    invalidUser: () => optional('PORTAL_INVALID_USER', 'qa_invalido'),
    invalidPass: () => optional('PORTAL_INVALID_PASS', 'ClaveIncorrecta#2026'),
    secondaryUser: () => optional('PORTAL_SECONDARY_USER'),
    secondaryPass: () => optional('PORTAL_SECONDARY_PASS'),
    extraUrls: (): Record<string, string> => {
      const raw = optional('PORTAL_EXTRA_URLS');
      const map: Record<string, string> = {};
      for (const pair of raw.split(',').map((s) => s.trim()).filter(Boolean)) {
        const idx = pair.indexOf('=');
        if (idx > 0) map[pair.slice(0, idx).trim()] = pair.slice(idx + 1).trim();
      }
      return map;
    },
  },
  db: {
    authMode: () => optional('DB_AUTH_MODE', 'SQL'),
    server: () => required('DB_SERVER'),
    catalog: () => required('DB_CATALOG'),
    user: () => optional('DB_USER'),
    pass: () => optional('DB_PASS'),
  },
  services: {
    host: () => optional('SERVICES_HOST'),
    list: (): ServiceDef[] =>
      optional('WINDOWS_SERVICES')
        .split(',')
        .map((s) => s.trim())
        .filter(Boolean)
        .map((entry) => {
          const [name, role] = entry.split('|');
          return { name: name.trim(), role: (role ?? 'Servicio Windows crítico').trim() };
        }),
  },
  apis: {
    soapWsdlUrl: () => optional('SOAP_WSDL_URL'),
    soapUser: () => optional('SOAP_USER'),
    soapPass: () => optional('SOAP_PASS'),
    restBaseUrl: () => optional('REST_API_BASE_URL'),
    restTokenUrl: () => optional('REST_API_TOKEN_URL'),
    restUser: () => optional('REST_API_USER'),
    restPass: () => optional('REST_API_PASS'),
  },
  paths: {
    excelDir: () => optional('EXCEL_DIR', 'Documentacion/Casos de Prueba'),
    excelSheet: () => optional('EXCEL_SHEET', 'Test Cases'),
    informesDir: () => optional('INFORMES_DIR', 'Informes'),
    evidenciasDir: () => optional('EVIDENCIAS_DIR', '.tmp/evidencias_qa'),
    sessionStatePath: () => optional('SESSION_STATE_PATH', 'session-state.json'),
    sipecomLogoPath: () => optional('SIPECOM_LOGO_PATH', 'execution/qa_executor/assets/logo_sipecom.png'),
  },
} as const;
