function gui_chat
	% Simple text chat GUI over a serial link (921600 baud, 8N1).
	%
	% A message is the UTF-8 text bytes followed by one end-of-message byte (0x04).
	% Same format in both directions, any length.
	%   - Send: type in the lower box, press Send. Bytes + 0x04 go to the FPGA.
	%   - Receive: the FPGA can send a message at any time; the GUI collects bytes
	%     until it sees 0x04, then shows the text and how many bytes it was.

	% Comment out the next line, then uncomment the lines
	% related to your OS
	%error('You must edit this file first!');

	% Use this line for Windows
	% Edit 'COM4' to match your port
	% (use serialportlist to list the serial ports visible from Matlab)
	h.port=serialport('COM3',921600);

	% Use this line for Linux
	% Edit '/dev/ttyUSB1' to match your port
	% (use serialportlist to list the serial ports visible from Matlab)
	% (also use "chmod 777 /dev/ttyUSB*" as root to enable access)
%	h.port=serialport('/dev/ttyUSB1',921600);

	% Use this line for Mac OS X
	% Edit '/dev/tty.usbserial-210376B5B9DC1' to match your port
	% (use serialportlist to list the serial ports visible from Matlab)
%	h.port=serialport('/dev/tty.usbserial-210376B5B9DC1',921600);

	EOT=4;   % end-of-message byte

	% Initialize UI
	h.closefig=0;
	h.senddat=0;
	h.rxbuf=[];
	h.fig=uifigure('Position',[300 300 520 460],'Name','Chat');
	set(h.fig,'CloseRequestFcn',@closefig);

	g=uigridlayout(h.fig,[3 2]);
	g.RowHeight={'1x',90,26};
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

	h.status=uilabel(g,'Text','Ready');
	h.status.Layout.Row=3;
	h.status.Layout.Column=[1 2];

	% Main loop
	h.error='';
	while true
		% Check for a close figure request
		if (h.closefig==1)
			break;
		end

		% Send a message
		if (h.senddat==1)
			h.senddat=0;
			txt=strjoin(h.in.Value,newline);
			txt=strrep(txt,char(13),'');
			data=unicode2native(txt,'UTF-8');
			data(data==EOT)=[];              % never send the end marker inside text
			if (~isempty(data))
				write(h.port,[data EOT],'uint8');
				addtext(sprintf('You (%d bytes): %s',numel(data),txt));
				h.in.Value={''};
				h.status.Text=sprintf('Sent %d bytes',numel(data));
			end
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
				txt=native2unicode(msg,'UTF-8');
				addtext(sprintf('Them (%d bytes): %s',numel(msg),txt));
				h.status.Text=sprintf('Received %d bytes',numel(msg));
			end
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
	% Helper functions
	function addtext(str)
		lines=strsplit(strrep(str,char(13),''),newline)';
		h.log.Value=[h.log.Value; lines];
		try
			scroll(h.log,'bottom');
		catch
		end
	end
end