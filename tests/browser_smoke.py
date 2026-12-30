"""Run locally with Python Playwright + Chromium. Supabase is mocked; no live writes."""
from pathlib import Path
from threading import Thread
from http.server import ThreadingHTTPServer, SimpleHTTPRequestHandler
from playwright.sync_api import sync_playwright
import os
os.chdir(Path(__file__).resolve().parents[1])
server=ThreadingHTTPServer(('127.0.0.1',0),SimpleHTTPRequestHandler)
Thread(target=server.serve_forever,daemon=True).start()
base=f'http://127.0.0.1:{server.server_port}/'
mock=Path('tests/mock-supabase.js').read_text()
with sync_playwright() as p:
 b=p.chromium.launch(**({'executable_path':os.environ['CHROMIUM_PATH']} if os.environ.get('CHROMIUM_PATH') else {}),args=['--no-sandbox'])
 for role,width in [('owner',1280),('attendant',390),('supervisor',390)]:
  page=b.new_page(viewport={'width':width,'height':820})
  errors=[]
  page.on('pageerror',lambda e:errors.append(str(e)))
  page.route('https://cdn.jsdelivr.net/**',lambda r:r.fulfill(status=200,content_type='application/javascript',body=mock))
  page.route('https://fonts.googleapis.com/**',lambda r:r.fulfill(status=200,content_type='text/css',body=''))
  page.goto(base+'?role='+role)
  page.locator('#app').wait_for(state='visible',timeout=10000)
  assert page.locator('#farmName').inner_text()=='Golden Yolk'
  assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
  if role=='attendant':
   assert page.get_by_text('Report problem',exact=True).is_visible()
   page.screenshot(path='/tmp/layerfarm-attendant.png')
   assert not page.locator('#mobileNav [data-nav=manage]').count()
   page.locator('#mobileNav [data-nav=tasks]').click()
   page.locator('[data-action=task][data-id=t1]').click()
   page.locator('[data-action=task-record]').click()
   page.locator('[name=good]').fill('50')
   page.locator('#dialog button[type=submit]').click()
   page.locator('#dialogTitle').get_by_text('Collect eggs',exact=False).wait_for()
   page.locator('#dialog button[type=submit]').click()
   page.get_by_text('✓ Task completed.',exact=True).wait_for()
   assert page.evaluate('mockData.task_completions.length')==1
  else:
   navigation='#desktopNav' if width>=960 else '#mobileNav'
   page.locator(navigation+' [data-nav=reports]').click()
   assert page.get_by_text('Ada James',exact=False).first.is_visible()
   page.locator('[data-action=review-record]').first.click()
   page.locator('[name=review_status]').select_option('follow_up')
   page.locator('[name=review_note]').fill('Check egg counts.')
   page.locator('#dialog button[type=submit]').click()
   page.get_by_text('✓ Saved successfully.',exact=True).wait_for()
   page.locator(navigation+' [data-nav=manage]').click()
   assert page.get_by_text('Ada James',exact=True).is_visible()
   if role=='owner':
    page.locator('[data-action=invite]').click()
    page.locator('#dialog [name=email]').fill('staff@test.local')
    page.locator('#dialog [name=house_id]').select_option('h1')
    page.locator('#dialog button[type=submit]').click()
    page.locator('#inviteLink').wait_for()
    page.locator('[data-action=close-dialog]').click()
   else:
    assert page.locator('[data-action=invite]').count()==0
   page.locator('[data-action=manage-tab][data-id=checklist]').click()
   page.locator('[data-action=edit-task][data-id=t1]').click()
   page.locator('#dialog [name=title]').fill('Collect and count eggs')
   page.locator('#dialog button[type=submit]').click()
   page.get_by_text('Collect and count eggs',exact=False).wait_for()
  page.locator('button.profile-button').click()
  page.locator('#view [name=full_name]').fill('Updated Name')
  page.locator('#view [data-form=profile] button[type=submit]').click()
  page.get_by_text('✓ Saved successfully.',exact=True).wait_for()
  assert page.locator('#personName').inner_text()=='Updated Name'
  page.locator('[data-action=password]').click()
  assert page.locator('#dialog [name=current_password]').is_visible()
  page.locator('[data-action=close-dialog]').click()
  assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
  assert not errors,errors
  print(role,'PASS')
  if role=='owner':page.screenshot(path='/tmp/layerfarm-owner.png')
  page.close()
 b.close()
server.shutdown()
