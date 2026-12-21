#!/usr/bin/env python3
"""Analizador de la actualización y los ensayos (U3 / Examen Transversal; Python 3, solo biblioteca estándar).

Lee los registros de los observadores y del proveedor y reconstruye la cronología:

  update: u1 grupo nuevo observado, u2 primer destino nuevo healthy, u3 dos destinos nuevos healthy,
          u4 primer destino base en draining o retirado, u5 grupo base ausente y destinos solo del grupo
          nuevo. Mínimo de destinos healthy por muestra, respuestas no 200 / functional=false,
          coexistencia de versiones, distribución por versión y backend, versión final y huecos.

  demand: d0 inicio de carga, d1 CPU promedio > objetivo, d2 AlarmHigh en ALARM,
          d3 actividad "Launching", d4 destino nuevo healthy, d5 fin de carga,
          d6 actividad "Terminating", d7 capacidad final estable = mínimo.
  fault:  t0 inyección, t1 destino afectado no healthy, t2 actividad del ASG por salud,
          t3 sustituta InService, t4 sustituta healthy en el TG, t5 primera respuesta 200
          functional=true de la sustituta, t6 afectada ausente del ASG y del TG.

Los criterios de aceptación se pasan por CLI (valores del plan autorizado); el analizador no
los inventa. Emite Markdown con veredicto ACEPTADO / NO ACEPTADO.

Ejemplos:
  analyze_trial.py --mode update --http evidencias/X_actualizacion_http.csv --aws evidencias/X_actualizacion_aws.csv \
      --expected-version et --expected-build 1a2b3c4 --out evidencias/analisis_actualizacion.md
  analyze_trial.py --mode demand --http evidencias/X_demanda_http.csv --aws evidencias/X_demanda_aws.csv \
      --activities evidencias/X_activities.csv --d0 2026-12-13T14:05:10Z --d5 2026-12-13T14:10:10Z \
      --out evidencias/analisis_demanda.md
  analyze_trial.py --mode fault --http ... --aws ... --activities ... --t0 2026-12-13T15:00:03Z \
      --affected i-0123456789abcdef0 --out evidencias/analisis_falla.md
"""
import argparse
import csv
import json
import pathlib
import sys
from collections import Counter, defaultdict
from datetime import datetime, timezone


# ---------------------------------------------------------------------------
# Utilidades
# ---------------------------------------------------------------------------

def ts(value):
    """Convierte ISO 8601 (Z, +00:00, con o sin milisegundos) a datetime UTC; None si vacío."""
    if value is None:
        return None
    value = str(value).strip()
    if not value:
        return None
    value = value.replace('Z', '+00:00')
    try:
        dt = datetime.fromisoformat(value)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def fmt(dt):
    return dt.strftime('%Y-%m-%dT%H:%M:%SZ') if dt else '—'


def delta(a, b):
    """Segundos entre b y a (a - b); None si falta alguno."""
    if a is None or b is None:
        return None
    return (a - b).total_seconds()


def fsec(sec):
    if sec is None:
        return '—'
    sign = '-' if sec < 0 else ''
    sec = abs(int(round(sec)))
    return f'{sign}{sec // 60} min {sec % 60:02d} s ({sign}{sec} s)'


def num(value):
    try:
        return float(value)
    except (TypeError, ValueError):
        return None


def read_csv(path):
    if not path:
        return []
    with open(path, newline='', encoding='utf-8') as fh:
        return list(csv.DictReader(fh))


def parse_pairs(text, sep=':'):
    """'i-1:InService:Healthy:lt3 i-2:...' -> lista de listas."""
    return [item.split(sep) for item in (text or '').split() if item]


def group_ids(row):
    return {p[0] for p in parse_pairs(row.get('instancias'))}


def group_state(row, iid):
    for p in parse_pairs(row.get('instancias')):
        if p[0] == iid:
            return p[1] if len(p) > 1 else ''
    return None


def group_of(row, iid):
    """Grupo (sufijo tras el prefijo, p. ej. 'asg' o 'asg-et') de una instancia según instancias_grupo."""
    for p in parse_pairs(row.get('instancias_grupo')):
        if p[0] == iid:
            return p[1] if len(p) > 1 else ''
    return None


def groups_in(row):
    """Nombres cortos de los grupos presentes en la muestra (columna grupos: nombre:deseada:inservice:healthy)."""
    return [p[0] for p in parse_pairs(row.get('grupos'))]


def tg_group_pairs(row):
    """[(id, estado, grupo)] desde tg_grupo."""
    return [(p[0], p[1] if len(p) > 1 else '', p[2] if len(p) > 2 else '') for p in parse_pairs(row.get('tg_grupo'))]


def tg_state(row, iid):
    for p in parse_pairs(row.get('tg_detalle')):
        if p[0] == iid:
            return p[1] if len(p) > 1 else ''
    return None


def max_gap(times):
    times = sorted(t for t in times if t)
    if len(times) < 2:
        return None, None
    gaps = [(b - a).total_seconds() for a, b in zip(times, times[1:])]
    return max(gaps), sum(gaps) / len(gaps)


def load_events(path):
    """Eventos del Portal exportados (JSON por archivo) desde un directorio."""
    events = []
    if not path:
        return events
    for f in sorted(pathlib.Path(path).rglob('*.json')):
        if f.name == 'operator.json':
            continue
        try:
            events.append(json.loads(f.read_text(encoding='utf-8')))
        except (OSError, ValueError):
            continue
    return events


# ---------------------------------------------------------------------------
# Datos comunes
# ---------------------------------------------------------------------------

class Trial:
    def __init__(self, args):
        self.a = args
        self.http = read_csv(args.http)
        self.aws = read_csv(args.aws)
        self.acts = read_csv(args.activities)
        self.metrics = read_csv(args.metrics)
        self.alarms = read_csv(args.alarms)
        self.events = load_events(args.events)
        for r in self.http:
            r['_t'] = ts(r.get('enviada_utc'))
        for r in self.aws:
            r['_t'] = ts(r.get('utc'))
        for r in self.acts:
            r['_t'] = ts(r.get('inicio_utc'))
        self.http.sort(key=lambda r: r['_t'] or datetime.min.replace(tzinfo=timezone.utc))
        self.aws.sort(key=lambda r: r['_t'] or datetime.min.replace(tzinfo=timezone.utc))
        self.acts.sort(key=lambda r: r['_t'] or datetime.min.replace(tzinfo=timezone.utc))

    # --- referencias ---
    def baseline(self, t_ref):
        before = [r for r in self.aws if r['_t'] and r['_t'] <= t_ref]
        row = before[-1] if before else (self.aws[0] if self.aws else {})
        return group_ids(row) if row else set()

    def first_activity(self, prefix, since, extra=None):
        for r in self.acts:
            if r['_t'] and r['_t'] >= since and r.get('descripcion', '').startswith(prefix):
                if extra is None or extra(r):
                    return r
        return None

    # --- calidad HTTP ---
    def http_quality(self, since=None):
        rows = [r for r in self.http if since is None or (r['_t'] and r['_t'] >= since)]
        ok = [r for r in rows if r.get('http_code') == '200' and r.get('functional') == 'true']
        bad = [r for r in rows if not (r.get('http_code') == '200' and r.get('functional') == 'true')]
        by_backend = Counter(r.get('instance_id') or 'sin_identidad' for r in ok)
        bad_by_backend = Counter(r.get('instance_id') or 'sin_identidad' for r in bad)
        wrong = []
        for r in ok:
            problems = []
            if self.a.expect_version and r.get('app_version') != self.a.expect_version:
                problems.append('app_version=' + (r.get('app_version') or '∅'))
            if self.a.expect_build and r.get('build') != self.a.expect_build:
                problems.append('build=' + (r.get('build') or '∅'))
            if self.a.expect_student and r.get('student') != self.a.expect_student:
                problems.append('student=' + (r.get('student') or '∅'))
            if self.a.expect_course and r.get('course') != self.a.expect_course:
                problems.append('course=' + (r.get('course') or '∅'))
            if self.a.expect_x and r.get('x') != str(self.a.expect_x):
                problems.append('x=' + (r.get('x') or '∅'))
            if problems:
                wrong.append((r, problems))
        gap_http, cad_http = max_gap([r['_t'] for r in self.http])
        gap_aws, cad_aws = max_gap([r['_t'] for r in self.aws])
        return {
            'total': len(rows), 'ok': len(ok), 'bad': bad, 'by_backend': by_backend,
            'bad_by_backend': bad_by_backend, 'wrong': wrong,
            'gap_http': gap_http, 'cad_http': cad_http, 'gap_aws': gap_aws, 'cad_aws': cad_aws,
        }

    def coverage_ok(self, q):
        return (q['gap_http'] is not None and q['gap_http'] <= self.a.http_gap_max
                and q['gap_aws'] is not None and q['gap_aws'] <= self.a.aws_gap_max)


# ---------------------------------------------------------------------------
# Informe
# ---------------------------------------------------------------------------

class Report:
    def __init__(self):
        self.lines = []

    def __call__(self, text=''):
        self.lines.append(text)

    def table(self, header, rows):
        self('| ' + ' | '.join(header) + ' |')
        self('|' + '|'.join('---' for _ in header) + '|')
        for row in rows:
            self('| ' + ' | '.join(str(c) for c in row) + ' |')
        self()

    def text(self):
        return '\n'.join(self.lines) + '\n'


def common_sections(rep, tr, q):
    rep('## Respuestas HTTP (observador independiente)')
    rep()
    rep(f'- Peticiones analizadas: {q["total"]} · 200 con functional=true: {q["ok"]} · otras: {len(q["bad"])}')
    rep(f'- Hueco máximo HTTP: {q["gap_http"] if q["gap_http"] is None else round(q["gap_http"], 1)} s '
        f'(tolerancia {tr.a.http_gap_max} s) · cadencia media {q["cad_http"] and round(q["cad_http"], 2)} s')
    rep(f'- Hueco máximo AWS: {q["gap_aws"] if q["gap_aws"] is None else round(q["gap_aws"], 1)} s '
        f'(tolerancia {tr.a.aws_gap_max} s) · cadencia media {q["cad_aws"] and round(q["cad_aws"], 2)} s')
    rep()
    rep('Distribución de respuestas 200 functional=true por backend:')
    rep()
    rep.table(['instance_id', 'respuestas'], sorted(q['by_backend'].items()) or [['—', 0]])
    if q['bad']:
        rep('Respuestas distintas de 200/functional=true por backend:')
        rep()
        rows = []
        per = defaultdict(list)
        for r in q['bad']:
            per[r.get('instance_id') or 'sin_identidad'].append(r)
        for iid, rs in sorted(per.items()):
            codes = Counter(r.get('http_code') for r in rs)
            rows.append([iid, len(rs), ', '.join(f'{c}×{n}' for c, n in codes.items()),
                         fmt(rs[0]['_t']), fmt(rs[-1]['_t'])])
        rep.table(['instance_id', 'n', 'códigos', 'primera', 'última'], rows)
    if q['wrong']:
        rep(f'**Respuestas 200 con identidad/versión inesperada: {len(q["wrong"])}** '
            f'(ej.: {", ".join(q["wrong"][0][1])})')
        rep()


def verdict(rep, criteria):
    rep('## Criterios de aceptación (plan autorizado)')
    rep()
    rep.table(['Criterio', 'Resultado', 'Detalle'],
              [[c, 'Cumple' if ok else '**No cumple**', d] for c, ok, d in criteria])
    accepted = all(ok for _, ok, _ in criteria)
    rep(f'## Veredicto: **{"ACEPTADO" if accepted else "NO ACEPTADO"}**')
    rep()
    return accepted


# ---------------------------------------------------------------------------
# Modo demanda
# ---------------------------------------------------------------------------

def analyze_demand(tr):
    a = tr.a
    rep = Report()
    d0 = ts(a.d0)
    if d0 is None:
        sys.exit('--d0 es obligatorio en modo demand (UTC de inicio de carga)')
    d5 = ts(a.d5)
    if d5 is None:
        stops = [ts(e.get('at_utc')) for e in tr.events if e.get('kind') == 'load_stopped']
        d5 = min((s for s in stops if s), default=None)

    base = tr.baseline(d0)

    # d1: primer punto de CPU promedio > objetivo (métricas exportadas o, si faltan, observe_aws)
    d1, d1_src = None, ''
    floor0 = d0.replace(second=0, microsecond=0)
    for r in tr.metrics:
        t, v = ts(r.get('utc')), num(r.get('cpu_avg'))
        if t and t >= floor0 and v is not None and v > a.target:
            d1, d1_src = t, f'metrics_export ({v} %)'
            break
    if d1 is None:
        for r in tr.aws:
            t, v = ts(r.get('cpu_utc')), num(r.get('cpu_avg'))
            if t and t >= floor0 and v is not None and v > a.target:
                d1, d1_src = t, f'observe_aws, datapoint ({v} %)'
                break

    # d2: AlarmHigh -> ALARM
    d2, d2_src = None, ''
    for r in tr.alarms:
        t = ts(r.get('utc'))
        if r.get('tipo') == 'AlarmHigh' and r.get('a') == 'ALARM' and t and t >= d0:
            d2, d2_src = t, 'alarm_history'
            break
    if d2 is None:
        for r in tr.aws:
            if r['_t'] and r['_t'] >= d0 and r.get('alarm_high') == 'ALARM':
                d2, d2_src = r['_t'], 'observe_aws (primera observación)'
                break

    # d3 / d6: actividades del ASG
    act3 = tr.first_activity('Launching', d0)
    d3 = act3['_t'] if act3 else None
    policy_cause = bool(act3 and ('TargetTracking' in act3.get('causa', '') or 'alarm' in act3.get('causa', '').lower()))
    act6 = tr.first_activity('Terminating', d5 or d0)
    d6 = act6['_t'] if act6 else None

    # identidades nuevas y d4
    seen = set()
    for r in tr.aws:
        if r['_t'] and r['_t'] >= d0:
            seen |= group_ids(r)
    new_ids = sorted(seen - base)
    d4, d4_id = None, None
    for r in tr.aws:
        if r['_t'] and r['_t'] >= d0:
            for iid in new_ids:
                if tg_state(r, iid) == 'healthy':
                    d4, d4_id = r['_t'], iid
                    break
        if d4:
            break

    # capacidad observada
    desired = [int(num(r['desired'])) for r in tr.aws if r['_t'] and r['_t'] >= d0 and num(r.get('desired')) is not None]
    cap_min, cap_max = (min(desired), max(desired)) if desired else (None, None)

    # d7: desde una fila en adelante (hasta el final) deseada = inservice = healthy = mínimo
    d7 = None
    rows = [r for r in tr.aws if r['_t'] and r['_t'] >= (d6 or d5 or d0)]

    def at_min(r):
        return all(num(r.get(k)) == a.min_cap for k in ('desired', 'inservice', 'tg_healthy', 'tg_total'))
    for i, r in enumerate(rows):
        if all(at_min(x) for x in rows[i:]):
            d7 = r['_t']
            break

    q = tr.http_quality(since=None)
    served_new = {iid: q['by_backend'].get(iid, 0) for iid in new_ids}

    rep('# Análisis del ensayo de demanda y autoescalamiento')
    rep()
    rep(f'- Generado: {fmt(datetime.now(timezone.utc))} · objetivo CPU {a.target} % · capacidad plan {a.min_cap}/{a.max_cap}')
    rep(f'- Fuentes: `{a.http}` · `{a.aws}` · `{a.activities}`'
        + (f' · `{a.metrics}`' if a.metrics else '') + (f' · `{a.alarms}`' if a.alarms else ''))
    rep(f'- Instancias base en d0: {", ".join(sorted(base)) or "—"}')
    rep()
    rep('## Cronología')
    rep()
    rep.table(['Marca', 'Hecho', 'UTC', 'Δ desde d0', 'Fuente'], [
        ['d0', 'Inicio de carga', fmt(d0), '0', 'manual (respuesta del Portal)'],
        ['d1', f'CPU promedio > {a.target} %', fmt(d1), fsec(delta(d1, d0)), d1_src or '—'],
        ['d2', 'AlarmHigh → ALARM', fmt(d2), fsec(delta(d2, d0)), d2_src or '—'],
        ['d3', 'Actividad «Launching»', fmt(d3), fsec(delta(d3, d0)), (act3 or {}).get('descripcion', '—')[:90]],
        ['d4', f'Destino nuevo healthy ({d4_id or "—"})', fmt(d4), fsec(delta(d4, d0)), 'observe_aws'],
        ['d5', 'Fin de carga', fmt(d5), fsec(delta(d5, d0)), 'manual / evento load_stopped'],
        ['d6', 'Actividad «Terminating»', fmt(d6), fsec(delta(d6, d0)), (act6 or {}).get('descripcion', '—')[:90]],
        ['d7', f'Capacidad final estable = {a.min_cap}', fmt(d7), fsec(delta(d7, d0)), 'observe_aws'],
    ])
    rise, fall = delta(d3, d0), delta(d6, d5)
    rep('## Tiempos frente a lo esperado')
    rep()
    rep.table(['Indicador', 'Esperado (plan)', 'Observado', 'Lectura'], [
        ['Aumento (d3 − d0)', f'{a.rise_min}–{a.rise_max} min', fsec(rise),
         '—' if rise is None else ('dentro' if a.rise_min * 60 <= rise <= a.rise_max * 60 else 'fuera de lo esperado')],
        ['Reducción (d6 − d5)', f'{a.fall_min}–{a.fall_max} min', fsec(fall),
         '—' if fall is None else ('dentro' if a.fall_min * 60 <= fall <= a.fall_max * 60 else 'fuera de lo esperado')],
        ['Capacidad mín / máx (deseada)', f'{a.min_cap} / {a.max_cap}', f'{cap_min} / {cap_max}', ''],
    ])
    rep('Identidades nuevas y si atendieron /api/check: '
        + (', '.join(f'{k} ({v} respuestas 200)' for k, v in served_new.items()) or '—'))
    rep()
    common_sections(rep, tr, q)

    unexplained = len(q['bad']) - a.explained_failures
    criteria = [
        ('Escalamiento atribuido a la política (d3 con causa de alarma)', bool(act3) and policy_cause,
         (act3 or {}).get('causa', 'sin actividad de lanzamiento')[:160]),
        (f'Capacidad máxima alcanzada = {a.max_cap}', cap_max == a.max_cap, f'máx. deseada observada {cap_max}'),
        ('Instancia nueva healthy que atiende /api/check', bool(d4) and any(v > 0 for v in served_new.values()),
         ', '.join(f'{k}: {v}' for k, v in served_new.items()) or 'sin instancia nueva'),
        (f'Reducción hasta el mínimo ({a.min_cap})', bool(d6) and bool(d7), f'd6 {fmt(d6)} · d7 {fmt(d7)}'),
        ('Sin fallos HTTP fuera de lo explicado', unexplained <= 0,
         f'{len(q["bad"])} no-200 (explicados declarados: {a.explained_failures})'),
        ('Identidad, versión y build esperados en las respuestas 200', not q['wrong'], f'{len(q["wrong"])} inesperadas'),
        ('Cobertura de observación', tr.coverage_ok(q),
         f'HTTP {q["gap_http"]} s ≤ {a.http_gap_max} · AWS {q["gap_aws"]} s ≤ {a.aws_gap_max}'),
        ('Sin cambios manuales de capacidad', not a.manual_intervention,
         'declarado por el operador' if a.manual_intervention else 'ninguno declarado'),
    ]
    rep('_Escalamiento (criterios 1–4) y calidad funcional (5–7) se evalúan por separado; '
        'pocas respuestas no prueban un reparto porcentual exacto._')
    rep()
    return rep, verdict(rep, criteria)


# ---------------------------------------------------------------------------
# Modo falla
# ---------------------------------------------------------------------------

def analyze_fault(tr):
    a = tr.a
    rep = Report()
    t0 = ts(a.t0)
    if t0 is None or not a.affected:
        sys.exit('--t0 y --affected son obligatorios en modo fault')
    aff = a.affected
    base = tr.baseline(t0)
    after = [r for r in tr.aws if r['_t'] and r['_t'] >= t0]

    # t1: destino afectado no healthy
    t1, t1_state = None, ''
    for r in after:
        s = tg_state(r, aff)
        if s != 'healthy':
            t1, t1_state = r['_t'], s or 'ausente'
            break

    # t2: actividad del ASG por salud tras t0
    def health_cause(r):
        text = (r.get('causa', '') + ' ' + r.get('descripcion', '')).lower()
        return 'health' in text or aff in text
    act2 = None
    for r in tr.acts:
        if r['_t'] and r['_t'] >= t0 and health_cause(r):
            act2 = r
            break
    t2 = act2['_t'] if act2 else None

    # sustituta: primera instancia nueva del grupo tras t0
    sub = None
    for r in after:
        new = sorted(group_ids(r) - base)
        if new:
            sub = new[0]
            break
    t3 = t4 = t5 = None
    if sub:
        t3 = next((r['_t'] for r in after if group_state(r, sub) == 'InService'), None)
        t4 = next((r['_t'] for r in after if tg_state(r, sub) == 'healthy'), None)
        t5 = next((r['_t'] for r in tr.http if r['_t'] and r['_t'] >= t0 and r.get('instance_id') == sub
                   and r.get('http_code') == '200' and r.get('functional') == 'true'), None)

    # t6: afectada ausente del ASG y del TG
    t6, t6_src = ts(a.t6), 'wait_removed.sh'
    if t6 is None:
        t6_src = 'observe_aws'
        t6 = next((r['_t'] for r in after if aff not in group_ids(r) and tg_state(r, aff) is None), None)

    healthy_after = [num(r.get('tg_healthy')) for r in after if num(r.get('tg_healthy')) is not None]
    min_healthy = int(min(healthy_after)) if healthy_after else None
    last = after[-1] if after else {}
    final_ok = bool(last) and num(last.get('tg_healthy')) == a.min_cap and num(last.get('desired')) == a.min_cap \
        and aff not in group_ids(last) and tg_state(last, aff) is None

    q = tr.http_quality(since=None)
    after_q = tr.http_quality(since=t0)
    bad_after = after_q['bad']
    bad_other = [r for r in bad_after if (r.get('instance_id') or 'sin_identidad') != aff]

    rep('# Análisis del ensayo de falla y remediación automática')
    rep()
    rep(f'- Generado: {fmt(datetime.now(timezone.utc))} · afectada `{aff}` · sustituta `{sub or "—"}`')
    rep(f'- Fuentes: `{a.http}` · `{a.aws}` · `{a.activities}`')
    rep(f'- Instancias base en t0: {", ".join(sorted(base)) or "—"}')
    rep()
    rep('## Cronología y tiempos')
    rep()
    rep.table(['Marca', 'Hecho', 'UTC', 'Δ desde t0', 'Límite'], [
        ['t0', f'Falla inyectada en {aff}', fmt(t0), '0', '—'],
        ['t1', f'Destino afectado no healthy ({t1_state or "—"})', fmt(t1), fsec(delta(t1, t0)), f'≤ {a.t1_max} s'],
        ['t2', 'Actividad del ASG por salud', fmt(t2), fsec(delta(t2, t0)), '—'],
        ['t3', f'Sustituta {sub or "—"} InService', fmt(t3), fsec(delta(t3, t0)), '—'],
        ['t4', 'Sustituta healthy en el TG', fmt(t4), fsec(delta(t4, t0)), '—'],
        ['t5', 'Primera 200 functional=true de la sustituta', fmt(t5), fsec(delta(t5, t0)), f'≤ {a.t5_max} s'],
        ['t6', f'Afectada ausente del ASG y del TG ({t6_src})', fmt(t6), fsec(delta(t6, t0)), '—'],
    ])
    if act2:
        rep(f'Actividad t2: «{act2.get("descripcion", "")[:160]}» — causa: «{act2.get("causa", "")[:300]}»')
        rep()
    rep('## Impacto')
    rep()
    rep(f'- Respuestas no 200 desde t0: {len(bad_after)} '
        f'({", ".join(f"{k}: {v}" for k, v in after_q["bad_by_backend"].items()) or "ninguna"})')
    rep(f'- De backends distintos de la afectada: {len(bad_other)}')
    rep(f'- Capacidad healthy mínima observada desde t0: {min_healthy}')
    rep(f'- Estado final: deseada {last.get("desired", "—")} · healthy {last.get("tg_healthy", "—")} · '
        f'afectada {"ausente" if aff not in group_ids(last) else "presente"}')
    rep()
    common_sections(rep, tr, q)

    criteria = [
        (f'Detección: t1 − t0 ≤ {a.t1_max} s', delta(t1, t0) is not None and delta(t1, t0) <= a.t1_max, fsec(delta(t1, t0))),
        ('Acción automática del ASG por salud (t2)', act2 is not None, (act2 or {}).get('descripcion', 'sin actividad')[:120]),
        (f'Recuperación funcional con la sustituta: t5 − t0 ≤ {a.t5_max} s',
         delta(t5, t0) is not None and delta(t5, t0) <= a.t5_max, fsec(delta(t5, t0))),
        (f'Capacidad final {a.min_cap} healthy sin la afectada', final_ok, f'healthy {last.get("tg_healthy", "—")}'),
        ('Degradación solo en la afectada (o explicada)', len(bad_other) <= a.explained_failures,
         f'{len(bad_other)} no-200 de otros backends (explicados declarados: {a.explained_failures})'),
        ('Identidad, versión y build esperados en las respuestas 200', not q['wrong'], f'{len(q["wrong"])} inesperadas'),
        ('Cobertura de observación', tr.coverage_ok(q),
         f'HTTP {q["gap_http"]} s ≤ {a.http_gap_max} · AWS {q["gap_aws"]} s ≤ {a.aws_gap_max}'),
        ('Sin intervención manual', not a.manual_intervention,
         'declarada por el operador' if a.manual_intervention else 'ninguna declarada'),
    ]
    rep('_Un 200 de otra instancia durante la falla demuestra continuidad, no recuperación: t5 exige el ID '
        'de la sustituta. La alarma informativa no acredita la reparación._')
    rep()
    return rep, verdict(rep, criteria)


# ---------------------------------------------------------------------------
# Modo actualización (reemplazo de ASG)
# ---------------------------------------------------------------------------

def analyze_update(tr):
    a = tr.a
    rep = Report()
    if not a.expect_version or not a.expect_build:
        sys.exit('--expected-version y --expected-build son obligatorios en modo update')
    ws, we = ts(a.window_start), ts(a.window_end)
    http_all = [r for r in tr.http if r['_t']]
    aws_all = [r for r in tr.aws if r['_t']]
    if not aws_all:
        sys.exit('El registro AWS está vacío')
    ws = ws or min([r['_t'] for r in aws_all] + [r['_t'] for r in http_all])
    we = we or max([r['_t'] for r in aws_all] + [r['_t'] for r in http_all])
    http = [r for r in http_all if ws <= r['_t'] <= we]
    aws = [r for r in aws_all if ws <= r['_t'] <= we]

    # grupos: el nuevo es el presente en la última muestra; el base, cualquier otro observado
    final_groups = groups_in(aws[-1]) if aws else []
    new_g = a.new_group or (final_groups[-1] if final_groups else '')
    base_groups = sorted({g for r in aws for g in groups_in(r)} - {new_g})
    new_ids = {iid for r in aws for iid, *_ in [p for p in parse_pairs(r.get('instancias_grupo'))]
               if group_of(r, iid) == new_g}

    def healthy_new(r):
        return sum(1 for i, st, g in tg_group_pairs(r) if st == 'healthy' and g == new_g)

    u1 = next((r['_t'] for r in aws if new_g in groups_in(r)), None)
    u2 = next((r['_t'] for r in aws if healthy_new(r) >= 1), None)
    u3 = next((r['_t'] for r in aws if healthy_new(r) >= 2), None)
    base_ids = {i for r in aws for i, st, g in tg_group_pairs(r) if g in base_groups}
    u4 = None
    for r in aws:
        if u3 and r['_t'] >= u3:
            present = {i for i, st, g in tg_group_pairs(r)}
            if any(st == 'draining' and g in base_groups for i, st, g in tg_group_pairs(r)) or (base_ids - present):
                u4 = r['_t']
                break

    def only_new(r):
        pairs = tg_group_pairs(r)
        return (groups_in(r) == [new_g] and pairs and all(g == new_g and st == 'healthy' for i, st, g in pairs))
    u5 = None
    for i, r in enumerate(aws):
        if only_new(r) and all(only_new(x) for x in aws[i:]):
            u5 = r['_t']
            break

    # destinos healthy por muestra
    hs = [(r['_t'], int(num(r.get('tg_healthy')) or 0)) for r in aws if num(r.get('tg_healthy')) is not None]
    min_h = min((h for _, h in hs), default=None)
    low = [(t, h) for t, h in hs if h < a.min_healthy]

    # HTTP en la ventana
    def ok(r):
        return r.get('http_code') == '200' and r.get('functional') == 'true'
    bad = [r for r in http if not ok(r)]
    ident_wrong = [r for r in http if ok(r) and (
        r.get('student') != a.expect_student or r.get('course') != a.expect_course or r.get('x') != str(a.expect_x))]
    first_new = next((r['_t'] for r in http if ok(r) and r.get('app_version') == a.expect_version), None)
    last_base = None
    for r in http:
        if ok(r) and r.get('app_version') == a.base_version:
            last_base = r['_t']
    final = [r for r in http if u5 and r['_t'] >= u5]
    final_ok = [r for r in final if ok(r) and r.get('app_version') == a.expect_version
                and r.get('build') == a.expect_build and r.get('instance_id') in new_ids]
    final_pct = (100.0 * len(final_ok) / len(final)) if final else None
    others = Counter((r.get('app_version') or '∅', r.get('build') or '∅', r.get('instance_id') or '∅')
                     for r in final if r not in final_ok)

    # distribución por minuto
    per_min = defaultdict(Counter)
    backends = defaultdict(set)
    for r in http:
        m = r['_t'].replace(second=0, microsecond=0)
        key = r.get('app_version') if ok(r) else f'HTTP {r.get("http_code")}'
        per_min[m][key or '∅'] += 1
        if ok(r):
            backends[m].add(f'{r.get("instance_id")}({r.get("app_version")})')
    versions = sorted({k for c in per_min.values() for k in c})

    gap_http, cad_http = max_gap([r['_t'] for r in http])
    gap_aws, cad_aws = max_gap([r['_t'] for r in aws])
    edge_http = max(delta(http[0]['_t'], ws) or 0, delta(we, http[-1]['_t']) or 0) if http else None

    rep('# Análisis de la actualización por reemplazo de ASG')
    rep()
    rep(f'- Generado: {fmt(datetime.now(timezone.utc))} · versión esperada `{a.expect_version}` · build `{a.expect_build}` '
        f'· versión de partida `{a.base_version}`')
    rep(f'- Ventana analizada: {fmt(ws)} → {fmt(we)} ({fsec(delta(we, ws))})')
    rep(f'- Fuentes: `{a.http}` · `{a.aws}`' + (f' · `{a.activities}`' if a.activities else ''))
    rep(f'- Grupo nuevo: `{new_g or "—"}` · grupo(s) base: {", ".join(f"`{g}`" for g in base_groups) or "—"}')
    rep(f'- IDs del grupo nuevo: {", ".join(sorted(new_ids)) or "—"} · IDs base en el Target Group: {", ".join(sorted(base_ids)) or "—"}')
    rep()
    rep('## Marcas del reemplazo (hora de la muestra AWS que lo observó)')
    rep()
    rep.table(['Marca', 'Hecho', 'UTC', 'Δ desde u1'], [
        ['u1', 'Grupo nuevo observado', fmt(u1), '0' if u1 else '—'],
        ['u2', 'Primer destino nuevo healthy', fmt(u2), fsec(delta(u2, u1))],
        ['u3', 'Dos destinos nuevos healthy', fmt(u3), fsec(delta(u3, u1))],
        ['u4', 'Primer destino base en draining o retirado', fmt(u4), fsec(delta(u4, u1))],
        ['u5', 'Grupo base ausente y destinos solo nuevos (healthy)', fmt(u5), fsec(delta(u5, u1))],
    ])
    rep('## Capacidad saludable')
    rep()
    rep(f'- Muestras AWS en la ventana: {len(hs)} · mínimo de destinos healthy: {min_h} (criterio ≥ {a.min_healthy})')
    if low:
        rep(f'- Muestras bajo el mínimo: {len(low)} (primera {fmt(low[0][0])}, última {fmt(low[-1][0])})')
    rep()
    rep('## Respuestas HTTP (observador independiente)')
    rep()
    rep(f'- Peticiones en la ventana: {len(http)} · 200 con functional=true: {len(http) - len(bad)} · otras: {len(bad)}')
    rep(f'- Coexistencia: primera `{a.expect_version}` {fmt(first_new)} · última `{a.base_version}` {fmt(last_base)}')
    rep(f'- Desde u5: {len(final)} respuestas; {len(final_ok)} con `{a.expect_version}`, build `{a.expect_build}` e ID del grupo nuevo'
        + (f' ({final_pct:.1f} %)' if final_pct is not None else ''))
    if others:
        rep('- Respuestas finales distintas de lo esperado: '
            + '; '.join(f'{v}/{b}/{i} ×{n}' for (v, b, i), n in others.most_common(5)))
    rep(f'- Hueco máximo HTTP: {gap_http and round(gap_http, 1)} s (tolerancia {a.http_gap_max}) · '
        f'AWS: {gap_aws and round(gap_aws, 1)} s (tolerancia {a.aws_gap_max})')
    rep()
    if bad:
        rep.table(['enviada_utc', 'HTTP', 'curl', 'functional', 'instance_id', 'app_version', 'error'],
                  [[fmt(r['_t']), r.get('http_code'), r.get('curl_exit'), r.get('functional'), r.get('instance_id') or '—',
                    r.get('app_version') or '—', (r.get('error') or '')[:60]] for r in bad[:30]])
    rep('Distribución por minuto (respuestas por versión y backends que respondieron):')
    rep()
    rep.table(['minuto UTC'] + versions + ['backends'],
              [[m.strftime('%H:%M')] + [per_min[m].get(v, 0) for v in versions] + [' '.join(sorted(backends[m]))]
               for m in sorted(per_min)])

    criteria = [
        (f'≥ {a.min_healthy} destinos healthy en cada muestra AWS de la ventana', min_h is not None and not low,
         f'mínimo {min_h}; {len(low)} muestras bajo el criterio'),
        ('0 respuestas no 200 o functional=false en la ventana', not bad, f'{len(bad)} respuestas'),
        ('Reemplazo concluido (u5: grupo base ausente, destinos solo nuevos y healthy)', u5 is not None, fmt(u5)),
        (f'Final: 100 % `{a.expect_version}` + build `{a.expect_build}` de IDs del grupo nuevo',
         bool(final) and len(final_ok) == len(final), f'{len(final_ok)}/{len(final)}'),
        ('Identidad a004/c50/X esperada en las respuestas 200', not ident_wrong, f'{len(ident_wrong)} inesperadas'),
        ('Cobertura de observación',
         gap_http is not None and gap_http <= a.http_gap_max and gap_aws is not None and gap_aws <= a.aws_gap_max,
         f'HTTP {gap_http and round(gap_http, 1)} s ≤ {a.http_gap_max} · AWS {gap_aws and round(gap_aws, 1)} s ≤ {a.aws_gap_max}'
         + (f' · borde HTTP {round(edge_http, 1)} s' if edge_http else '')),
        ('Sin intervención manual', not a.manual_intervention,
         'declarada por el operador' if a.manual_intervention else 'ninguna declarada'),
    ]
    rep('_La coexistencia de versiones entre u2 y u5 está permitida por el plan; la versión final se juzga desde u5. '
        'Que el apply termine no prueba el reemplazo: u5 se obtiene de la API._')
    rep()
    return rep, verdict(rep, criteria)


# ---------------------------------------------------------------------------

def main(argv=None):
    p = argparse.ArgumentParser(description='Analizador de la actualización (update) y de los ensayos (demand, fault).')
    p.add_argument('--mode', required=True, choices=['update', 'demand', 'fault'])
    p.add_argument('--http', required=True, help='CSV de observe_http.sh')
    p.add_argument('--aws', required=True, help='CSV de observe_aws.sh')
    p.add_argument('--activities', help='CSV de activities.sh (obligatorio en demand y fault)')
    p.add_argument('--metrics', help='CSV de metrics_export.sh (opcional, mejora d1)')
    p.add_argument('--alarms', help='CSV de alarm_history.sh (opcional, mejora d2)')
    p.add_argument('--events', help='Directorio de eventos del Portal exportados (opcional, d5)')
    p.add_argument('--out', help='Archivo Markdown de salida (por defecto, solo pantalla)')
    # marcas
    p.add_argument('--d0'); p.add_argument('--d5')
    p.add_argument('--t0'); p.add_argument('--t6'); p.add_argument('--affected')
    # criterios del plan
    p.add_argument('--target-cpu', '--target', dest='target', type=float, default=40.0,
                   help='Objetivo de CPU media de la política (%%), según el plan')
    p.add_argument('--window-start', help='Inicio UTC de la ventana declarada (update)')
    p.add_argument('--window-end', help='Fin UTC de la ventana declarada (update)')
    p.add_argument('--min-healthy', type=int, default=2, help='Destinos healthy mínimos por muestra (update)')
    p.add_argument('--new-group', help='Nombre corto del grupo nuevo (p. ej. asg-et); por defecto, el de la última muestra')
    p.add_argument('--base-version', default='u3-0.1.2', help='Versión de partida (coexistencia en update)')
    p.add_argument('--min-cap', type=int, default=2)
    p.add_argument('--max-cap', type=int, default=3)
    p.add_argument('--rise-min', type=float, default=4); p.add_argument('--rise-max', type=float, default=8)
    p.add_argument('--fall-min', type=float, default=15); p.add_argument('--fall-max', type=float, default=20)
    p.add_argument('--t1-max', type=float, default=60); p.add_argument('--t5-max', type=float, default=600)
    p.add_argument('--http-gap-max', type=float, default=7); p.add_argument('--aws-gap-max', type=float, default=30)
    p.add_argument('--explained-failures', type=int, default=0,
                   help='No-200 explicados y aceptados por el plan (fuera de la afectada en falla)')
    p.add_argument('--manual-intervention', action='store_true', help='Declarar una intervención manual')
    p.add_argument('--expected-version', '--expect-version', dest='expect_version', default='et')
    p.add_argument('--expected-build', '--expect-build', dest='expect_build')
    p.add_argument('--expect-student', default='a004')
    p.add_argument('--expect-course', default='c50')
    p.add_argument('--expect-x', type=int, default=4)
    args = p.parse_args(argv)

    if args.mode in ('demand', 'fault') and not args.activities:
        p.error('--activities es obligatorio en los modos demand y fault')
    tr = Trial(args)
    rep, accepted = {'update': analyze_update, 'demand': analyze_demand, 'fault': analyze_fault}[args.mode](tr)
    text = rep.text()
    if args.out:
        pathlib.Path(args.out).write_text(text, encoding='utf-8')
        print(f'Informe: {args.out}')
    print(text)
    return 0 if accepted else 1


if __name__ == '__main__':
    sys.exit(main())
