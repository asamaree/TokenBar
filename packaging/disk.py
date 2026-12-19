import os, dmgbuild, sys
app = os.path.abspath('.build/TokenBar.app')
dmgbuild.build_dmg(sys.argv[1], 'TokenBar '+sys.argv[2], settings=dict(
    files=[app], symlinks={'Applications':'/Applications'},
    icon_locations={'TokenBar.app':(145,186),'Applications':(435,186)},
    icon_size=102, text_size=13, window_rect=((180,150),(580,340)),
    background=os.path.abspath('.build/install.png'),
    icon=app+'/Contents/Resources/TokenBar.icns', size='40M', format='UDZO'))
