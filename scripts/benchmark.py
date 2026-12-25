import csv
import json
import os
import subprocess
from pathlib import Path
from statistics import median

# Запуск из корня проекта. Ключ -0 разделяет результаты нулевым байтом.
cmd = ['psql', os.environ['DATABASE_URL'], '-XqAt', '-0', '-f', 'scripts/benchmark.sql']
data = subprocess.check_output(cmd)
rows = [json.loads(row) for row in data.split(b'\0') if row.strip()]

# В каждом варианте три запуска по четыре запроса.
assert len(rows) == 24

names = ['Платежи за день', 'Последние 20 поездок', 'Выручка за неделю по моделям',
         'Обновление даты платежей (до 5000 строк)']
out = Path('docs/results')
out.mkdir(exist_ok=True)
plans = {}
with (out / 'benchmark-summary.csv').open('w', encoding='utf-8-sig', newline='') as f:
    table = csv.writer(f, delimiter=';')
    table.writerow(['Запрос', 'Индексы', '1, мс', '2, мс', '3, мс', 'Медиана, мс',
                    'Буферы из кеша', 'Прочитано блоков (shared read)'])
    for label, start in [('Без двух индексов', 0), ('С индексами', 12)]:
        plans[label] = {}
        for i, name in enumerate(names):
            runs = [rows[start + i + 4*j][0] for j in range(3)]
            plans[label][name] = runs
            times = [run['Execution Time'] for run in runs]
            hits = median(run['Plan']['Shared Hit Blocks'] for run in runs)
            reads = median(run['Plan']['Shared Read Blocks'] for run in runs)
            table.writerow([name, label, *times, median(times), hits, reads])
            print(name, label, median(times), 'мс')

with (out / 'benchmark-plans.json').open('w') as f:
    json.dump(plans, f, ensure_ascii=False, indent=2)
