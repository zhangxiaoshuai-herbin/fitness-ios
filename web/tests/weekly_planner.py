"""Verify weekly availability, equipment, preview edits and adoption on mobile."""
import os
from functools import partial
from http.server import ThreadingHTTPServer
from pathlib import Path
from threading import Thread

from playwright.sync_api import expect, sync_playwright
from report_navigation import StaticFiles


def check(browser, origin):
    context=browser.new_context(viewport={'width':402,'height':874},is_mobile=True,has_touch=True,timezone_id='Asia/Shanghai')
    pg=context.new_page()
    pg.set_default_timeout(7500)
    errors=[]
    pg.on('pageerror',lambda e:errors.append(str(e)))
    pg.clock.set_fixed_time('2026-12-14T10:30:00+08:00')
    pg.goto(origin+'#train')
    checked=pg.evaluate("""()=>{
        const catalog=new Map(MovementLibrary.map(e=>[e.name,e]));
        let n=0;
        for(let mask=1;mask<128;mask++){
          const days=[0,1,2,3,4,5,6].filter(i=>mask&(1<<i));
          for(const equipment of ['徒手','哑铃','健身房'])for(const experienced of [false,true])
          for(const split of ['按经验安排','每周三次全身','推拉腿分化'])for(const minutes of [15,45]){
            const plan=WeekPlanner.generate(days,experienced,{equipment,minutes,goal:'体重管理',split});
            const parts={'上肢训练':'推拉','下肢训练':'腿','推训练':'推','拉训练':'拉','腿部训练':'腿','全身力量':'推拉腿'};
            if(plan.length!==7)throw Error('missing weekday');
            for(const [i,session] of plan.entries()){
              const moves=session.entries;
              if(!!moves.length!==days.includes(i))throw Error('availability');
              const here=parts[session.title]||'', next=parts[plan[(i+1)%7].title]||'';
              if([...here].some(p=>next.includes(p)))throw Error('adjacent muscle '+mask+split);
              if(minutes<=20&&moves.length>3)throw Error('short session');
              if(new Set(moves.map(x=>x.name)).size!==moves.length)throw Error('duplicate');
              for(const e of moves){
                const found=catalog.get(e.name);
                if(!found||found.unit!==(e.name==='轻松步行'?'分钟':'次'))throw Error('unknown '+e.name);
                if(equipment!=='健身房'&&!['徒手',equipment].includes(found.gear))throw Error('wrong gear '+e.name);
              }
            }
            const strength=plan.filter(s=>parts[s.title]);
            if(split==='推拉腿分化'&&experienced&&days.length>=5&&equipment!=='徒手'){
              if(strength.length!==Math.min(6,days.length))throw Error('strength frequency');
              for(const part of '推拉腿')if(strength.filter(s=>parts[s.title].includes(part)).length!==2)throw Error('split coverage');
            }else if(strength.some(s=>['推训练','拉训练','腿部训练'].includes(s.title)))throw Error('ineligible split');
            n++;
          }
        }
        return n;
    }""")
    assert checked==4572
    def click(page, name):
        page.get_by_role('button',name=name,exact=True).click()
    def select(name,value):
        pg.locator('dialog [name='+name+']').select_option(value)
    def fits():
        assert pg.locator('dialog').evaluate('d=>d.scrollWidth<=d.clientWidth+1')
    pg.goto(origin+'#today')
    expect(pg.locator('.today-hero')).to_contain_text('每周练几天')
    click(pg,'帮我排课')
    pg.locator('.profile-fields summary').click()
    pg.locator('[name=heightCM]').fill('176.5')
    pg.locator('[name=weightKG]').fill('70.5')
    pg.locator('[name=planCarb]').first.check()
    fits()
    expect(pg.locator('[name=equipment]')).to_have_value('徒手')
    expect(pg.locator('#day-count')).to_contain_text('力量 2 天')
    select('split','每周三次全身')
    expect(pg.locator('#day-count')).to_contain_text('力量 3 天')
    pg.get_by_role('checkbox',name='周三',exact=True).uncheck()
    expect(pg.locator('[name=frequency]')).to_have_value('2')
    expect(pg.locator('[name=split]')).to_have_value('按经验安排')
    select('frequency','5')
    select('equipment','健身房')
    select('level','有训练经验')
    select('minutes','45 分钟')
    select('goal','增肌增力')
    select('split','推拉腿分化')
    expect(pg.locator('#day-count')).to_contain_text('力量 5 天')
    pg.set_viewport_size({'width':320,'height':568})
    fits()
    click(pg,'预览一周安排')
    fits()
    expect(pg.locator('.suggest-day')).to_have_count(7)
    expect(pg.locator('.suggest-day').first).to_contain_text('3 组 × 6 次')
    expect(pg.locator('.suggest-day').first).to_contain_text('高碳日')
    assert pg.evaluate('!data.bodyProfile')
    click(pg,'编辑周一动作')
    fits()
    pg.locator('[name=amount0]').fill('11')
    click(pg,'保存动作安排')
    expect(pg.locator('.suggest-day').first).to_contain_text('3 组 × 11 次')
    assert pg.evaluate('!data.plannerPrefs')
    click(pg,'调整条件')
    expect(pg.locator('[name=split]')).to_have_value('推拉腿分化')
    click(pg,'预览一周安排')
    expect(pg.locator('.suggest-day').first).to_contain_text('3 组 × 11 次')
    click(pg,'采用此计划')
    pg.reload()
    expect(pg.locator('.today-hero')).not_to_contain_text('每周练几天')
    assert pg.evaluate('data.bodyProfile.heightCM===176.5 && data.bodyProfile.weightKG===70.5 && data.dietPrefs.carbDays[0]===0 && !data.plannerPrefs.bodyProfile')
    pg.goto(origin+'#profile')
    pg.locator('[data-action=body-profile]').click()
    pg.locator('[name=weightKG]').fill('')
    click(pg,'保存资料')
    assert pg.evaluate('data.bodyProfile.heightCM===176.5 && !data.bodyProfile.weightKG && data.dietPrefs.carbDays[0]===0')
    pg.goto(origin+'#train')
    expect(pg.locator('.dose-row').first).to_contain_text('3 组 × 11 次')
    assert pg.evaluate("data.plannerPrefs.minutes===45 && data.plan[6]==='休息' && data.plan[4]==='拉训练'")
    click(pg,'生成计划')
    expect(pg.locator('[name=split]')).to_have_value('推拉腿分化')
    select('frequency','6')
    click(pg,'预览一周安排')
    other=context.new_page()
    other.goto(origin+'#train')
    click(other,'手动编辑')
    other.locator('.profile-fields summary').click()
    expect(other.locator('[name=heightCM]')).to_have_value('176.5')
    other.locator('[name=planCarb]').last.check()
    other.locator('[name=day0]').fill('我的胸日')
    other.locator('dialog [type=submit]').click()
    click(pg,'采用此计划')
    expect(pg.locator('dialog')).not_to_be_visible()
    assert pg.evaluate("JSON.parse(localStorage.getItem(storageKey)).plan[0]==='我的胸日'")
    assert pg.evaluate("JSON.parse(localStorage.getItem(storageKey)).dietPrefs.carbDays.join()==='0,6'")
    assert not errors,errors
    context.close()


if __name__ == '__main__':
    root = Path(__file__).resolve().parents[1] / 'dist'
    with ThreadingHTTPServer(('127.0.0.1',0),partial(StaticFiles,directory=str(root))) as server:
        Thread(target=server.serve_forever,daemon=True).start()
        try:
            with sync_playwright() as p:
                browser=p.chromium.launch(executable_path=os.getenv('PLAYWRIGHT_CHROMIUM_EXECUTABLE'))
                check(browser,f'http://127.0.0.1:{server.server_port}/')
                browser.close()
        finally:
            server.shutdown()
    print('PASS 4572 weekly plans, phone layout, preview edits, adoption and cross-tab changes')
