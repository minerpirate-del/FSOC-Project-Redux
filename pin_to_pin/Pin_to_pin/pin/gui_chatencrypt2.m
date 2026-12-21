function gui_chat
	% Simple text chat GUI over a serial link (921600 baud, 8N1).
	%
	% A message is the UTF-8 text bytes followed by one end-of-message byte (0x04).
	% Same format in both directions, any length.
	%   - Send: type in the lower box, press Send. Bytes + 0x04 go to the FPGA.
	%   - Receive: the FPGA can send a message at any time; the GUI collects bytes
	%     until it sees 0x04, then shows the text and how many bytes it was.
	%
	% Delivery status: after a message is sent the indicator under the text box
	% shows "Sending..." until the FPGA reports the result. The FPGA reports it as a
	% one-byte message [status 0x04]. The status bytes (0xF8, 0xF9) are never valid
	% UTF-8, so they cannot be confused with chat text. The result is then tagged
	% onto the sent message in the log: [SENT] or [UNSUCCESSFUL].
	%
	% Failure reports: every failed try is reported as [0xF7][reason][try][9 hex chars]
	% and shown in the log as an indented line saying why that try failed.
	%
	% Link statistics: every window the FPGA sends [0xFA][36 hex chars]
	% (six 24-bit counters). They are shown on the bottom line, never in the log.
	%
	% Mode button: switches THIS board between CT mode (encrypt what it sends, decrypt
	% what it receives) and PT mode (send and show text as it is). Request [F6][c or p][04],
	% the board answers [F5][c or p][C or P][04] and the button shows the mode in force.
	% The GUI puts the board in CT mode when it starts.
	% View PT / View CT: show the last message as text / as the bytes that went over the link.

	% GUI speed switch: must match const_gui_slow in gui_mailbox.vhd
	slow=true;   % false = 12 MHz (921600 baud), true = 1 MHz (76923 baud)
	baud=921600;
	if (slow)
		baud=76923;
	end

	% Use this line for Windows
	% Edit 'COM7' to match your port (the other copy uses the other board's port)
	% (use serialportlist to list the serial ports visible from Matlab)
	h.port=serialport('COM6',baud);

	% Use this line for Linux
%	h.port=serialport('/dev/ttyUSB1',baud);

	% Use this line for Mac OS X
%	h.port=serialport('/dev/tty.usbserial-210376B5B9DC1',baud);

	EOT=4;                   % end-of-message byte
	ST_SENT=hex2dec('F8');   % FPGA -> PC status: message delivered and verified
	ST_FAIL=hex2dec('F9');   % FPGA -> PC status: gave up, not delivered
	ST_STATS=hex2dec('FA');  % FPGA -> PC: link statistics packet
	ST_DBG=hex2dec('F7');    % FPGA -> PC: why a try failed
	ST_REPLY=hex2dec('F5');  % FPGA -> PC: reply to a PT/CT request [F5][P or C][S, R or -][bytes]
	CMD=hex2dec('F6');       % PC -> FPGA: PT/CT request [F6][P or C][04]
	SEND_TIMEOUT=45;         % seconds; safety net if the FPGA never reports a status

	% Initialize UI
	h.closefig=0;
	h.senddat=0;
	h.rxbuf=[];
	h.sending=false;         % a message is in flight, waiting for its status
	h.tagIdx=0;              % line in the log where the in-flight message ends
	h.sendTimer=[];
	h.lastLen=0;             % length of the last message sent (for failure reports)
	h.tot=[0 0];             % running totals of code / disparity errors since the GUI started
	h.askpt=0;               % PT button pressed: ask the FPGA for the plaintext of the last message
	h.askct=0;               % CT button pressed: ask the FPGA for the ciphertext of the last message
	h.askmode=0;             % mode button pressed: switch the board's PT/CT mode
	h.ctmode=true;           % mode the board reported last (the GUI sets CT at startup)
	h.fig=uifigure('Position',[300 300 720 460],'Name','Chat');
	set(h.fig,'CloseRequestFcn',@closefig);

	g=uigridlayout(h.fig,[5 2]);
	g.RowHeight={'1x',90,26,26,30};
	g.ColumnWidth={'1x',110};

	h.log=uitextarea(g,'Editable','off','Value',{''});
	h.log.Layout.Row=1;
	h.log.Layout.Column=[1 2];

	h.in=uitextarea(g,'Value',{''});
	h.in.Layout.Row=2;
	h.in.Layout.Column=1;

	h.send=uibutton(g,'push','Text','Send','ButtonPushedFcn',@sendbut);
	h.send.Layout.Row=2;
	h.send.Layout.Column=2;

	h.status=uilabel(g,'Text','Ready','FontColor',[0 0.5 0],'FontWeight','bold');
	h.status.Layout.Row=3;
	h.status.Layout.Column=[1 2];

	h.stats=uilabel(g,'Text','Link: waiting for stats...');
	h.stats.Layout.Row=4;
	h.stats.Layout.Column=[1 2];

	% PT / CT buttons: the FPGA keeps the last message, the GUI only asks for it
	gb=uigridlayout(g,[1 4]);
	gb.Layout.Row=5;
	gb.Layout.Column=[1 2];
	gb.ColumnWidth={220,110,110,'1x'};
	gb.Padding=[0 0 0 0];
	h.modeb=uibutton(gb,'push','Text','Mode: setting CT...','FontWeight','bold','ButtonPushedFcn',@modebut);
	h.modeb.Layout.Column=1;
	h.ptb=uibutton(gb,'push','Text','View PT','ButtonPushedFcn',@ptbut);
	h.ptb.Layout.Column=2;
	h.ctb=uibutton(gb,'push','Text','View CT','ButtonPushedFcn',@ctbut);
	h.ctb.Layout.Column=3;

	% start in a known mode: CT
	write(h.port,[CMD double('c') EOT],'uint8');

	% Main loop
	h.error='';
	while true
		% Check for a close figure request
		if (h.closefig==1)
			break;
		end

		% Send a message (one at a time: wait for the previous result first)
		if (h.senddat==1)
			h.senddat=0;
			if (~h.sending)
				txt=strjoin(h.in.Value,newline);
				txt=strrep(txt,char(13),'');
				data=unicode2native(txt,'UTF-8');
				data(data==EOT)=[];              % never send the end marker inside text
				if (~isempty(data))
					write(h.port,[data EOT],'uint8');
					addtext(sprintf('You (%d bytes): %s',numel(data),txt));
					h.tagIdx=numel(h.log.Value);  % last line of this message
					h.lastLen=numel(data);
					h.in.Value={''};
					setsending(true);
				end
			end
		end

		% PT / CT requests (the reply comes back like any other message)
		if (h.askpt==1)
			h.askpt=0;
			write(h.port,[CMD double('P') EOT],'uint8');
		end
		if (h.askct==1)
			h.askct=0;
			write(h.port,[CMD double('C') EOT],'uint8');
		end
		if (h.askmode==1)
			h.askmode=0;
			if (h.ctmode)
				write(h.port,[CMD double('p') EOT],'uint8');   % CT -> PT
			else
				write(h.port,[CMD double('c') EOT],'uint8');   % PT -> CT
			end
			h.modeb.Text='Mode: switching...';
		end

		% Receive whatever has arrived
		n=get(h.port,'NumBytesAvailable');
		if (n>0)
			new=read(h.port,n,'uint8');
			h.rxbuf=[h.rxbuf new(:)'];
			while true
				idx=find(h.rxbuf==EOT,1);
				if (isempty(idx))
					break;
				end
				msg=uint8(h.rxbuf(1:idx-1));
				h.rxbuf=h.rxbuf(idx+1:end);
				if (~isempty(msg) && msg(1)==ST_STATS)
					% link statistics from the FPGA: [0xFA][36 hex chars]
					showstats(msg(2:end));
				elseif (~isempty(msg) && msg(1)==ST_DBG)
					% failure report from the FPGA: [0xF7][reason][try][9 hex chars]
					showdbg(msg(2:end));
				elseif (~isempty(msg) && msg(1)==ST_REPLY)
					% PT / CT reply from the FPGA: [0xF5][P or C][S, R or -][bytes]
					showreply(msg(2:end));
				elseif (isscalar(msg) && msg==ST_SENT)
					% delivery status from the FPGA
					settag(' [SENT]');
					setsending(false);
				elseif (isscalar(msg) && msg==ST_FAIL)
					settag(' [UNSUCCESSFUL]');
					setsending(false);
				else
					txt=native2unicode(msg,'UTF-8');
					addtext(sprintf('Them (%d bytes): %s',numel(msg),txt));
				end
			end
		end

		% Safety net: the FPGA should always report a result, but never hang the GUI
		if (h.sending && toc(h.sendTimer)>SEND_TIMEOUT)
			settag(' [UNSUCCESSFUL]');
			setsending(false);
		end

		% Pause to prevent CPU saturation
		pause(0.02);

		% Update window
		drawnow;
	end

	% Clean up and exit
	h.port=[];
	delete(h.fig);
	if (~isempty(h.error))
		error(h.error);
	end

	% Callbacks
	function closefig(~,~)
		h.closefig=1;
	end
	function sendbut(~,~)
		h.senddat=1;
	end
	function ptbut(~,~)
		h.askpt=1;
	end
	function ctbut(~,~)
		h.askct=1;
	end
	function modebut(~,~)
		h.askmode=1;
	end

	% Helper functions
	function addtext(str)
		lines=strsplit(strrep(str,char(13),''),newline)';
		h.log.Value=[h.log.Value; lines];
		try
			scroll(h.log,'bottom');
		catch
		end
	end
	function settag(tag)
		% append a tag to the last line of the message that was sent
		if (h.tagIdx>=1 && h.tagIdx<=numel(h.log.Value))
			v=h.log.Value;
			v{h.tagIdx}=[v{h.tagIdx} tag];
			h.log.Value=v;
		end
		h.tagIdx=0;
	end
	function setsending(on)
		h.sending=on;
		if (on)
			h.sendTimer=tic;
			h.status.Text='Sending...';
			h.status.FontColor=[0.85 0.5 0];
			h.send.Enable='off';
		else
			h.status.Text='Ready';
			h.status.FontColor=[0 0.5 0];
			h.send.Enable='on';
		end
	end
	function s=showchar(v)
		% a byte as a printable character, if it is one
		if (v>=32 && v<127)
			s=['''' char(v) ''''];
		else
			s='(not plain text)';
		end
	end
	function showdbg(b)
        return;
		% [reason][try][5 hex a][2 hex b][2 hex c]
		if (numel(b)<11)
			return;
		end
		r=char(b(1));
		t=char(b(2));
		hx=char(b(3:11));
		a=hex2dec(hx(1:5));
		e=hex2dec(hx(6:7));
		x=hex2dec(hx(8:9));
		switch r
			case 'T'
				s=sprintf('try %s failed: no echo came back (timeout)',t);
			case 'L'
				s=sprintf('try %s failed: echo was %d bytes, sent %d',t,a,h.lastLen);
			case 'M'
				s=sprintf('try %s failed: echo byte %d of %d wrong: sent 0x%02X %s, got back 0x%02X %s', ...
					t,a,h.lastLen,e,showchar(e),x,showchar(x));
			case 'A'
				s=sprintf('try %s failed: no AUTH came back (timeout)',t);
			case 'H'
				s=sprintf('dropped their %d-byte message: AUTH never came (%s echoes sent)',a,t);
			otherwise
				s=sprintf('unknown report %s %s %s',r,t,hx);
		end
		addtext(['    -> ' s]);
	end
	function showreply(b)
		% reply to a PT/CT request: [P or C][S, R or -][bytes...], shown in its own window
		if (numel(b)<2)
			return;
		end
		code=char(b(1));
		dir=char(b(2));
		body=b(3:end);
		if (code=='p' || code=='c')
			% mode switch confirmed by the board
			h.ctmode=(dir=='C');
			if (h.ctmode)
				h.modeb.Text='Mode: CT (encrypted)';
				h.modeb.FontColor=[0 0.45 0];
				addtext('--- CT mode: sending encrypted, decrypting what arrives ---');
			else
				h.modeb.Text='Mode: PT (plain text)';
				h.modeb.FontColor=[0.8 0 0];
				addtext('--- PT mode: sending and showing plain text ---');
			end
			return;
		end
		if (code=='P')
			what='Plaintext';
		else
			what='Ciphertext';
		end
		switch dir
			case 'S'
				whose='last message sent from this board';
			case 'R'
				whose='last message received by this board';
			otherwise
				whose='no message yet';
		end
		if (code=='P')
			txt=native2unicode(body,'UTF-8');
			lines=strsplit(strrep(txt,char(13),''),newline)';
		else
			% 64 hex characters per encrypted 30-byte block: one block per line
			hx=char(body(:)');
			nb=ceil(numel(hx)/64);
			lines={''};
			for k=1:nb
				lines{k,1}=hx((k-1)*64+1:min(k*64,numel(hx)));
			end
		end
		f=uifigure('Name',sprintf('%s - %s (%d bytes)',what,whose,numel(body)),'Position',[350 350 640 300]);
		gl=uigridlayout(f,[1 1]);
		uitextarea(gl,'Editable','off','Value',lines,'FontName','Consolas');
	end
	function showstats(b)
		% six 24-bit counters as 36 hex characters:
		% chars, commas, code errors, disparity errors, messages, phase steps
		hx=char(b(:)');
		if (numel(hx)<36)
			return;
		end
		v=zeros(1,6);
		for k=1:6
			v(k)=hex2dec(hx((k-1)*6+(1:6)));
		end
		chars=v(1); commas=v(2); cerr=v(3); derr=v(4); msgs=v(5); steps=v(6);
		h.tot=h.tot+[cerr derr];
		if (chars>0)
			q=100*commas/chars;
		else
			q=0;
		end
		h.stats.Text=sprintf('chars %d | commas %d (%.2f%%) | code err %d (tot %d) | disp err %d (tot %d) | msgs %d | steps %d', ...
			chars,commas,q,cerr,h.tot(1),derr,h.tot(2),msgs,steps);
		if (chars==0 || commas==0)
			h.stats.FontColor=[0.8 0 0];        % red: no link
		elseif (cerr>0 || derr>0)
			h.stats.FontColor=[0.85 0.5 0];     % orange: bit errors
		else
			h.stats.FontColor=[0 0.5 0];        % green: clean
		end
	end
end
