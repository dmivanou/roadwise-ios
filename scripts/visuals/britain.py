"""Explicit Britain's source-bound concept art, never mirrored continental scenarios.
Highway Code 160, 172, 174, 184–190, 191–199, 258, road markings/signs.
England/Scotland/Wales only; no Northern Ireland extension or DVSA exam media.
"""
SPECIAL={
 16:'mixedWhiteSolidNear',17:'mixedWhiteSolidNear',18:'mixedWhiteBrokenNear',172:'mixedWhiteSolidNear',
 20:'redStuds',21:'amberStuds',22:'keepLeft',70:'keepLeft',120:'keepLeft',
 43:'giveWayLine',44:'yellowBox',45:'yellowBox',49:'roundabout',50:'roundabout',51:'roundabout',
 52:'miniRoundabout',53:'zebra',54:'zebra',57:'zigzag',71:'redX',
 175:'roundabout',176:'miniRoundabout',198:'nationalSpeedLimit',201:'doubleYellow',209:'roundabout',210:'roundabout'
}
# Conditions with unspecified multi-barrier layout or medical/legal recall stay textual.
TEXT={6,8,104,105,131,132,133,134,135,136,139,140,142,143,144,176,189,190,191,192}
def specialize(d):
 n=int(d['id'][-3:]);q=d['question'];prompt=q['original']['prompt']
 if n in TEXT:
  d.update(mode='text',reason='British legal/clinical recall or unspecified compound geometry; preserve source text.')
  if n in {104,131,133,134,135,136,189,190,191,192}:d['family']='first-aid'
  d.pop('diagram',None);return
 if n in SPECIAL:
  feature=SPECIAL[n]
  subject='roundabout' if feature in {'roundabout','miniRoundabout'} else 'lanes' if feature=='keepLeft' else 'signal' if feature=='redX' else 'sign' if feature=='nationalSpeedLimit' else 'roadLine'
  d['family']='roundabout' if subject=='roundabout' else 'signs' if subject=='sign' else 'control' if subject=='signal' else 'lane-change' if subject=='lanes' else 'markings'
  d.update(mode='memo',reason='British-specific after-answer concept; actual source condition bound, symbolic scale.')
  d['diagram']={'subject':subject,'britishFeature':feature,'evidence':[prompt],'condition':prompt,'beforeAnswer':False,'metrics':[],'scale':'symbolic-not-to-scale'}
 elif d['mode']=='memo':
  # Pelican's flashing amber is not a conventional solid amber or puffin phase.
  if n in {55,56}:d['diagram'].update(subject='signal',signal='flashingYellow',evidence=[prompt])
  # Colloquial light descriptions remain literal; do not assign a phase to puffin.
  if n==110:d['diagram'].update(subject='signal',signal='redYellow',evidence=[prompt])
  if n==111:d['diagram'].update(subject='signal',signal='yellow',evidence=[prompt])
  if n in {112,173,174}:d['diagram'].update(subject='pedestrian' if n!=112 else 'signal',signal=None,evidence=[prompt])
  # An unknown British single/double kerb line must never be drawn as a centre line.
  if n in {119,177,188,202,204}:d['diagram'].update(subject='sign',variant=None,lineStyle=None,lineColor=None,evidence=[prompt])
