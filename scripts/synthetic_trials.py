#!/usr/bin/env python3
"""Prueba local del analizador con datos SINTÉTICOS (Python 3, solo biblioteca estándar).

Genera registros con el mismo formato que observe_http.sh, observe_aws.sh y activities.sh para
tres escenarios y comprueba el veredicto de analyze_trial.py:

  1. demanda nominal                  -> ACEPTADO
  2. falla nominal                    -> ACEPTADO
  3. falla con sustituta tardía (t5 > 10 min) -> NO ACEPTADO

Los datos son ficticios: NO son evidencias de un ensayo y no deben copiarse a evidencias/.
Uso: python3 scripts/synthetic_trials.py [--keep DIR]
"""
import argparse
import csv
import pathlib
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta, timezone

HERE = pathlib.Path(__file__).resolve().parent
T = datetime(2030, 1, 1, 12, 0, 0, tzinfo=timezone.utc)  # fecha ficticia
BUILD = 'abc1234'
ASG = 'na-u3-c50-a004-asg'

HTTP_COLS = ['seq', 'programada_utc', 'enviada_utc', 'http_code', 'curl_exit', 'tiempo_s', 'functional',
             'app_version', 'build', 'student', 'course', 'x', 'instance_id', 'private_ip', 'az',
             'response_utc', 'error']
AWS_COLS = ['utc', 'desired', 'min', 'max', 'inservice', 'pending', 'terminating', 'instancias', 'tg_total',
            'tg_healthy', 'tg_unhealthy', 'tg_initial', 'tg_draining', 'tg_detalle', 'cpu_avg', 'cpu_max',
            'cpu_utc', 'alarm_high', 'alarm_low', 'alarm_unhealthy', 'alarm_5xx', 'act_id', 'act_estado',
            'act_inicio', 'act_descripcion']
ACT_COLS = ['actividad_id', 'inicio_utc', 'fin_utc', 'estado', 'progreso', 'descripcion', 'causa']


def z(dt, ms=False):
    return dt.strftime('%Y-%m-%dT%H:%M:%S.%f')[:-3] + 'Z' if ms else dt.strftime('%Y-%m-%dT%H:%M:%SZ')


def write(path, cols, rows):
    with open(path, 'w', newline='', encoding='utf-8') as fh:
        w = csv.DictWriter(fh, fieldnames=cols)
        w.writeheader()
        for r in rows:
            w.writerow({c: r.get(c, '') for c in cols})


def aws_rows(start, end, state_fn):
    rows, t = [], start
    while t <= end:
        s = state_fn(t)
        inst, tg = s['inst'], s['tg']
        rows.append({
            'utc': z(t), 'desired': s['desired'], 'min': 2, 'max': 3,
            'inservice': sum(1 for _, c, _ in inst if c == 'InService'),
            'pending': sum(1 for _, c, _ in inst if c.startswith('Pending')),
            'terminating': sum(1 for _, c, _ in inst if c.startswith('Terminating')),
            'instancias': ' '.join(f'{i}:{c}:{h}:lt1' for i, c, h in inst),
            'tg_total': len(tg), 'tg_healthy': sum(1 for _, st in tg if st == 'healthy'),
            'tg_unhealthy': sum(1 for _, st in tg if st == 'unhealthy'),
            'tg_initial': sum(1 for _, st in tg if st == 'initial'),
            'tg_draining': sum(1 for _, st in tg if st == 'draining'),
            'tg_detalle': ' '.join(f'{i}:{st}' for i, st in tg),
            'cpu_avg': s.get('cpu', ''), 'cpu_max': s.get('cpu_max', ''),
            'cpu_utc': z(t.replace(second=0) - timedelta(minutes=1)) if s.get('cpu') != '' else '',
            'alarm_high': s.get('high', 'OK'), 'alarm_low': s.get('low', 'OK'),
            'alarm_unhealthy': s.get('unh', 'OK'), 'alarm_5xx': 'OK',
        })
        t += timedelta(seconds=15)
    return rows


def http_rows(start, end, backend_fn):
    rows, t, seq = [], start, 0
    while t <= end:
        iid, code = backend_fn(t, seq)
        ok = code == 200
        rows.append({
            'seq': seq, 'programada_utc': z(t, True), 'enviada_utc': z(t + timedelta(milliseconds=5), True),
            'http_code': code, 'curl_exit': 0, 'tiempo_s': '0.012',
            'functional': 'true' if ok else 'false', 'app_version': 'u3-0.1.2', 'build': BUILD,
            'student': 'a004', 'course': 'c50', 'x': 4, 'instance_id': iid, 'private_ip': '10.4.10.11',
            'az': 'us-east-1a', 'response_utc': z(t), 'error': '',
        })
        t += timedelta(seconds=2)
        seq += 1
    return rows


# ---------------------------------------------------------------------------

def demand(d):
    m = lambda x: T + timedelta(minutes=x)  # noqa: E731

    def st(t):
        launched, healthy, removed = m(5), m(7), m(23)
        inst = [('i-aaaa', 'InService', 'Healthy'), ('i-bbbb', 'InService', 'Healthy')]
        tg = [('i-aaaa', 'healthy'), ('i-bbbb', 'healthy')]
        desired = 2
        if launched <= t < removed:
            desired = 3 if t < m(22) else 2
            c = 'Pending' if t < m(6) else ('Terminating' if t >= m(22) else 'InService')
            inst.append(('i-cccc', c, 'Healthy'))
            tg.append(('i-cccc', 'initial' if t < healthy else ('draining' if t >= m(22) else 'healthy')))
        cpu = 1.0
        if T <= t < m(5):
            cpu = 36.0
        elif m(5) <= t < m(6):
            cpu = 25.0
        high = 'ALARM' if m(3.5) <= t < m(6.5) else 'OK'
        low = 'ALARM' if m(21) <= t < m(22.5) else 'OK'
        return {'inst': inst, 'tg': tg, 'desired': desired, 'cpu': cpu, 'cpu_max': cpu * 2, 'high': high, 'low': low}

    write(d / 'dem_aws.csv', AWS_COLS, aws_rows(m(-2), m(30), st))

    def be(t, seq):
        live = ['i-aaaa', 'i-bbbb'] + (['i-cccc'] if m(7) <= t < m(22) else [])
        return live[seq % len(live)], 200
    write(d / 'dem_http.csv', HTTP_COLS, http_rows(m(-2), m(30), be))
    write(d / 'dem_act.csv', ACT_COLS, [
        {'actividad_id': 'a1', 'inicio_utc': z(m(5)), 'fin_utc': z(m(6)), 'estado': 'Successful', 'progreso': 100,
         'descripcion': 'Launching a new EC2 instance: i-cccc',
         'causa': f'At {z(m(5))} a monitor alarm TargetTracking-{ASG}-AlarmHigh-x in state ALARM triggered policy '
                  'na-u3-c50-a004-cpu-target changing the desired capacity from 2 to 3.'},
        {'actividad_id': 'a2', 'inicio_utc': z(m(22)), 'fin_utc': z(m(23)), 'estado': 'Successful', 'progreso': 100,
         'descripcion': 'Terminating EC2 instance: i-cccc',
         'causa': f'At {z(m(22))} a monitor alarm TargetTracking-{ASG}-AlarmLow-x in state ALARM triggered policy '
                  'na-u3-c50-a004-cpu-target changing the desired capacity from 3 to 2.'},
    ])
    return ['--mode', 'demand', '--http', d / 'dem_http.csv', '--aws', d / 'dem_aws.csv',
            '--activities', d / 'dem_act.csv', '--d0', z(T), '--d5', z(m(5)), '--expect-build', BUILD]


def fault(d, name, healthy_after_s):
    s_ = lambda x: T + timedelta(seconds=x)  # noqa: E731
    sub_inservice, sub_healthy = s_(healthy_after_s - 30), s_(healthy_after_s)

    def st(t):
        inst = [('i-bbbb', 'InService', 'Healthy')]
        tg = [('i-bbbb', 'healthy')]
        if t < s_(90):
            h = 'Healthy' if t < s_(40) else 'Unhealthy'
            c = 'InService' if t < s_(60) else 'Terminating'
            inst.insert(0, ('i-aaaa', c, h))
        if t < s_(75):
            tg.insert(0, ('i-aaaa', 'healthy' if t < s_(20) else ('unhealthy' if t < s_(45) else 'draining')))
        if t >= s_(45):
            inst.append(('i-dddd', 'InService' if t >= sub_inservice else 'Pending', 'Healthy'))
        if t >= sub_inservice:
            tg.append(('i-dddd', 'healthy' if t >= sub_healthy else 'initial'))
        return {'inst': inst, 'tg': tg, 'desired': 2, 'cpu': 1.0, 'cpu_max': 2.0,
                'unh': 'ALARM' if s_(60) <= t < s_(120) else 'OK'}

    write(d / f'{name}_aws.csv', AWS_COLS, aws_rows(s_(-120), s_(healthy_after_s + 300), st))

    def be(t, seq):
        if t < s_(20):
            iid = ['i-aaaa', 'i-bbbb'][seq % 2]
            return iid, (503 if t >= T and iid == 'i-aaaa' else 200)
        live = ['i-bbbb'] + (['i-dddd'] if t >= sub_healthy else [])
        return live[seq % len(live)], 200
    write(d / f'{name}_http.csv', HTTP_COLS, http_rows(s_(-120), s_(healthy_after_s + 300), be))
    write(d / f'{name}_act.csv', ACT_COLS, [
        {'actividad_id': 'f1', 'inicio_utc': z(s_(45)), 'fin_utc': z(sub_inservice), 'estado': 'Successful',
         'progreso': 100, 'descripcion': 'Launching a new EC2 instance: i-dddd',
         'causa': f'At {z(s_(45))} an instance was launched in response to an unhealthy instance needing to be replaced.'},
        {'actividad_id': 'f2', 'inicio_utc': z(s_(60)), 'fin_utc': z(s_(90)), 'estado': 'Successful',
         'progreso': 100, 'descripcion': 'Terminating EC2 instance: i-aaaa',
         'causa': f'At {z(s_(40))} an instance was taken out of service in response to an ELB system health check failure.'},
    ])
    return ['--mode', 'fault', '--http', d / f'{name}_http.csv', '--aws', d / f'{name}_aws.csv',
            '--activities', d / f'{name}_act.csv', '--t0', z(T), '--affected', 'i-aaaa', '--expect-build', BUILD]


def run(args, out):
    cmd = [sys.executable, '-I', str(HERE / 'analyze_trial.py'), *map(str, args), '--out', str(out)]
    res = subprocess.run(cmd, capture_output=True, text=True, check=False)
    text = out.read_text(encoding='utf-8') if out.exists() else res.stdout + res.stderr
    verdict = 'ACEPTADO' if '**ACEPTADO**' in text else ('NO ACEPTADO' if 'NO ACEPTADO' in text else 'ERROR')
    return verdict, res.returncode, text


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--keep', help='Conservar los datos e informes sintéticos en este directorio')
    a = p.parse_args()
    d = pathlib.Path(a.keep) if a.keep else pathlib.Path(tempfile.mkdtemp(prefix='u3_sintetico_'))
    d.mkdir(parents=True, exist_ok=True)

    cases = [
        ('demanda nominal', demand(d), 'ACEPTADO', d / 'analisis_demanda_sintetico.md'),
        ('falla nominal', fault(d, 'falla', 150), 'ACEPTADO', d / 'analisis_falla_sintetico.md'),
        ('falla con sustituta tardía', fault(d, 'falla_tarde', 700), 'NO ACEPTADO', d / 'analisis_falla_tarde.md'),
    ]
    failed = 0
    for name, args, expected, out in cases:
        verdict, code, text = run(args, out)
        ok = verdict == expected and (code == 0) == (expected == 'ACEPTADO')
        failed += not ok
        print(f'{"OK " if ok else "ERR"} {name}: {verdict} (esperado {expected}) -> {out}')
        if not ok:
            print(text[-2000:])
    print(f'Datos sintéticos en: {d}')
    return 1 if failed else 0


if __name__ == '__main__':
    sys.exit(main())
