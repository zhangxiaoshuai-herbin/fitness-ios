(() => {
  'use strict';

  // All guides use the same image space as the live 4:3 camera crop.
  const width = 400;
  const height = 300;
  const point = (label, x, y) => ({label, x: x / width, y: y / height});

  const templates = [
    {
      id: 'rack', name: '深蹲架', view: '正面略偏右', otherSide:'正面略偏左',
      instruction: '从正面略偏左或偏右拍，让两根前立柱竖直，露出一根后立柱和横梁。虚线会自动换边。',
      discoveryEdges: [["右后立柱",303,43,303,225]],
      rails: [["左前立柱",92,64,92,243],["右前立柱",258,64,258,243],["前横梁",92,64,258,64]],
      anchors: [
        point('左前立柱顶角', 92, 64),
        point('右后立柱顶角', 303, 43),
        point('右前立柱与底座交点', 258, 243)
      ],
      outline: [
        'M92 243V64H258V243 M101 240V73H249V240',
        'M92 64L137 43H303L258 64 M258 73L294 55V220 M303 43V225',
        'M82 243H111L149 222H124Z M247 243H271L311 222H286Z',
        'M258 185L301 162 M92 185L136 163'
      ],
      detail: ['M137 52V220 M101 110H113V102 M249 110H237V102']
    },
    {
      id: 'rackSide', name: '深蹲架 · 侧面', view: '训练者正侧面',
      instruction: '从训练者侧面看架体，让近侧两根立柱和侧面横梁贴合虚线。先做一次徒手下蹲，确认靠镜头一侧的髋、膝和脚踝全程可见。',
      discoveryEdges: [["底座",48,249,340,249]],
      rails: [["左立柱",88,63,88,249],["右立柱",304,63,304,249],["上横梁",88,63,304,63]],
      anchors: [
        point('近侧左立柱与横梁交点',88,63), point('近侧右立柱与横梁交点',304,63),
        point('近侧右立柱与底座交点',304,249)
      ],
      outline: ['M88 249V63H304V249 M96 248V71H296V248', 'M48 249H340V257H48Z'],
      detail: ['M110 192H282 M110 199H282']
    },
    {
      id: 'bench', name: '平板训练凳', view: '长边侧面，短边在右', otherSide:'长边侧面，短边在左',
      instruction: '从长边侧面拍，稍微转到能看见一条短边。露出两个支脚和整块凳垫，虚线会自动换边。',
      discoveryEdges: [["左支脚",110,169,103,222],["右支脚底座",256,235,309,235]],
      rails: [["凳垫长边",77,158,301,158],["右支脚",271,169,287,225]],
      anchors: [
        point('凳垫左侧近角', 77, 158),
        point('凳垫右侧远角', 322, 145),
        point('右支脚底座的右端', 309, 235)
      ],
      outline: [
        'M77 158L98 145H322L301 158Z M77 158V169H301V158 M301 169L322 156V145',
        'M110 169L103 222H115L125 169 M258 169L274 225H287L271 169',
        'M77 222H124L133 217H98L77 222V229H124L133 224V217',
        'M256 227H309V235H256Z M256 227L268 220H315L309 227'
      ],
      detail: ['M118 205H266 M116 211H268']
    },
    {
      id: 'pulldown', name: '高位下拉机', view: '侧面，配重塔在左', otherSide:'侧面，配重塔在右',
      instruction: '从侧面拍，配重塔在左或右都行。露出横梁和坐垫，虚线会自动换边。',
      discoveryEdges: [["坐垫",222,184,287,184],["配重塔内侧",136,66,136,245]],
      rails: [["配重塔外沿",86,54,86,245],["上横梁",86,54,275,54]],
      anchors: [
        point('配重塔左上角', 86, 54),
        point('伸出横梁的右上角', 275, 54),
        point('坐垫右端上角', 287, 184)
      ],
      outline: [
        'M86 245V54H275V64H96V245 M136 245V66H146V245',
        'M76 245H158V251H76Z M145 239H280V246H145',
        'M222 184H287V194H222Z M246 194V239H258V194',
        'M183 163H215Q221 163 221 169Q221 175 215 175H183Q177 175 177 169Q177 163 183 163',
        'M197 175V239'
      ],
      detail: [
        'M103 141H129V216H103Z M103 157H129 M103 173H129 M103 190H129',
        'M264 65V104 M227 117L247 106H280L300 117'
      ]
    },
    {
      id: 'legpress', name: '斜轨腿举机', view: '正侧面，靠背在左', otherSide:'正侧面，靠背在右',
      instruction: '从正侧面拍，靠背在左或右都行。露出固定底架和整条斜轨，虚线会自动换边。',
      rails: [["底架下沿",63,242,331,242],["固定斜轨",126,234,303,61]],
      anchors: [
        point('底架左端下角', 63, 242),
        point('斜轨顶端上角', 303, 61),
        point('底架右端下角', 331, 242)
      ],
      outline: [
        'M63 234H331V242H63Z M126 234L303 61L311 69L142 234',
        'M316 234L299 83 M327 234L308 78',
        'M74 154L86 148L125 197L154 186L160 197L122 213Z',
        'M97 189L85 234 M126 212L134 231'
      ],
      detail: ['M193 156L207 143L228 158L213 173Z M204 147L185 127L177 134L197 155']
    },
    {
      id: 'mat', name: '训练垫', view: '从长边侧拍，略高于垫面',
      instruction: '让训练垫长边横向入镜。镜头略高于垫面，直到近边与远边清楚分开，再为头、手和脚留出空间。',
      discoveryEdges: [["垫子侧边",49,226,82,177]],
      rails: [["垫子近边",49,226,350,226],["垫子远边",82,177,327,177]],
      anchors: [
        point('近边左角', 49, 226),
        point('远边右角', 327, 177),
        point('近边右角', 350, 226)
      ],
      outline: ['M49 226L82 177H327L350 226Z'],
      detail: ['M49 226V230H350V226']
    }
  ];

  // Bodyweight movements can use framing corners without a machine outline.
  const free = {
    id:'free', name:'全身取景', view:'全身入镜',
    instruction:'固定手机，退到能看全头顶和双脚的位置。先试做一次，手脚伸展时也要留在四角虚线内。',
    anchors:[], detail:[],
    outline:['M34 64V24H86','M314 24H366V64','M34 236V276H86','M314 276H366V236']
  };

  // Keep one exercise/equipment ID on either side of the gym. Transform
  // geometry once, in display coordinates, so directions are never reversed.
  const switchSide = text => text.replace(/[左右]/g, side => side==='左'?'右':'左');
  const reflected = ([label,x,y,u,v]) => [switchSide(label),width-x,y,width-u,v];
  const views = templates.flatMap(guide=>{
    if(!guide.otherSide)return [guide];
    return [guide,{
      ...guide,reverse:true,view:guide.otherSide,
      rails:guide.rails.map(reflected),
      discoveryEdges:guide.discoveryEdges?.map(reflected),
      anchors:guide.anchors.map(p=>({...p,label:switchSide(p.label),x:1-p.x}))
    }];
  });

  function renderOutline(id,reverse=false) {
    const template = id === free.id ? free : templates.find(item => item.id === id);
    if (!template) return '';
    const paths = pieces => pieces.map(d => '<path d="' + d + '"/>').join('');
    return '<svg xmlns="http://www.w3.org/2000/svg" aria-hidden="true" focusable="false" ' +
      'viewBox="0 0 400 300" preserveAspectRatio="none" width="100%" height="100%" ' +
      'style="display:block;pointer-events:none" fill="none" stroke-linecap="round" stroke-linejoin="round">' +
      (reverse && template.otherSide?'<g transform="translate(400 0) scale(-1 1)">':'<g>')+
      '<g stroke="#10160b" stroke-width="4" stroke-dasharray="8 6">' + paths(template.outline) + '</g>' +
      '<g class="guide-line" stroke="#d1ff6a" stroke-width="2" stroke-dasharray="8 6">' + paths(template.outline) + '</g>' +
      [...(template.rails||[]),...(template.discoveryEdges||[])].map(([,x,y,u,v],i)=>'<path data-rail="'+i+'" d="M'+x+' '+y+'L'+u+' '+v+'" />').join('')+
      '<g stroke="#e8f7d5" stroke-width="1.4" stroke-dasharray="3 5">' + paths(template.detail) + '</g></g></svg>';
  }

  globalThis.FitnessEquipment = {templates, views, free, renderOutline};
})();
