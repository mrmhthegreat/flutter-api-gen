(function(){
  var root=document.documentElement,KEY='fg-theme';
  var iconSun='<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2M12 20v2M4.9 4.9l1.4 1.4M17.7 17.7l1.4 1.4M2 12h2M20 12h2M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/></svg>';
  var iconMoon='<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"><path d="M21 12.8A9 9 0 1 1 11.2 3a7 7 0 0 0 9.8 9.8z"/></svg>';
  var tbtn=document.getElementById('theme');
  function paint(){tbtn.innerHTML=root.getAttribute('data-theme')==='dark'?iconSun:iconMoon;}
  tbtn.addEventListener('click',function(){
    var n=root.getAttribute('data-theme')==='dark'?'light':'dark';
    root.setAttribute('data-theme',n);try{localStorage.setItem(KEY,n)}catch(e){};paint();
  });paint();

  document.getElementById('menu').addEventListener('click',function(){document.body.classList.toggle('nav-open')});
  document.querySelectorAll('.sidebar a').forEach(function(a){a.addEventListener('click',function(){document.body.classList.remove('nav-open')})});

  // copy buttons
  document.querySelectorAll('.codewrap').forEach(function(w){
    var b=document.createElement('button');b.className='copy';b.type='button';b.textContent='Copy';
    b.addEventListener('click',function(){
      var t=w.querySelector('pre').textContent;
      (navigator.clipboard?navigator.clipboard.writeText(t):Promise.reject()).then(function(){
        b.textContent='Copied';b.classList.add('done');setTimeout(function(){b.textContent='Copy';b.classList.remove('done')},1400);
      }).catch(function(){var r=document.createRange();r.selectNodeContents(w.querySelector('pre'));var s=getSelection();s.removeAllRanges();s.addRange(r);});
    });
    w.appendChild(b);
  });

  // toc scrollspy
  var links=[].slice.call(document.querySelectorAll('.toc a'));
  if(links.length&&'IntersectionObserver' in window){
    var map={};links.forEach(function(a){map[a.getAttribute('href').slice(1)]=a});
    var io=new IntersectionObserver(function(es){
      es.forEach(function(e){if(e.isIntersecting){links.forEach(function(l){l.classList.remove('on')});var a=map[e.target.id];if(a)a.classList.add('on')}});
    },{rootMargin:'-70px 0px -70% 0px'});
    Object.keys(map).forEach(function(id){var el=document.getElementById(id);if(el)io.observe(el)});
  }

  // search (index is loaded from search-index.js so it also works from file://)
  var input=document.getElementById('q'),box=document.getElementById('results'),idx=window.SEARCH_INDEX||[],sel=-1;
  function esc(s){return s.replace(/[&<>"]/g,function(c){return{'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;'}[c]})}
  function run(){
    var q=input.value.trim().toLowerCase();sel=-1;
    if(!q){box.classList.remove('open');box.innerHTML='';return}
    var terms=q.split(/\s+/),out=[];
    idx.forEach(function(d){
      var h=(d.heading+' '+d.page).toLowerCase(),t=d.text.toLowerCase(),score=0,ok=true;
      terms.forEach(function(w){
        var s=0;if(h.indexOf(w)>-1)s+=6;if(d.heading.toLowerCase()===w)s+=6;var n=t.split(w).length-1;if(n)s+=Math.min(n,6);
        if(!s)ok=false;score+=s;
      });
      if(ok)out.push([score,d]);
    });
    out.sort(function(a,b){return b[0]-a[0]});out=out.slice(0,9);
    box.innerHTML=out.length?out.map(function(r){var d=r[1];
      return '<a href="'+d.url+'"><b>'+esc(d.heading)+'</b><span>'+esc(d.page)+' · '+esc(d.text.slice(0,110))+'…</span></a>'}).join('')
      :'<div class="none">No results for “'+esc(q)+'”</div>';
    box.classList.add('open');
  }
  input.addEventListener('input',run);
  input.addEventListener('keydown',function(e){
    var items=box.querySelectorAll('a');if(!items.length)return;
    if(e.key==='ArrowDown'||e.key==='ArrowUp'){e.preventDefault();sel=(sel+(e.key==='ArrowDown'?1:-1)+items.length)%items.length;items.forEach(function(a,i){a.classList.toggle('active',i===sel)})}
    if(e.key==='Enter'){e.preventDefault();(items[sel>=0?sel:0]).click();}
    if(e.key==='Escape'){box.classList.remove('open');input.blur()}
  });
  document.addEventListener('keydown',function(e){
    if(e.key==='/'&&document.activeElement!==input&&!/input|textarea/i.test(document.activeElement.tagName)){e.preventDefault();input.focus()}
  });
  document.addEventListener('click',function(e){if(!e.target.closest('.search'))box.classList.remove('open')});
})();
