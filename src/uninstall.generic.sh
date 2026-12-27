#!/bin/sh
echo "Uninstalling csf and lfd..."
echo

/usr/sbin/csf -f

if test `cat /proc/1/comm` = "systemd"
then
    systemctl disable csf-sshsync.path csf-cfupdate.timer
    systemctl stop csf-sshsync.path csf-cfupdate.timer
    systemctl disable csf.service
    systemctl disable lfd.service
    systemctl stop lfd.service
    systemctl stop csf.service

    rm -fv /usr/lib/systemd/system/csf.service
    rm -fv /usr/lib/systemd/system/lfd.service
    rm -fv /usr/lib/systemd/system/csf-sshsync.path /usr/lib/systemd/system/csf-sshsync.service
    rm -fv /usr/lib/systemd/system/csf-cfupdate.service /usr/lib/systemd/system/csf-cfupdate.timer
    rm -fv /etc/systemd/system/ssh.service.d/csf-sshsync.conf /etc/systemd/system/sshd.service.d/csf-sshsync.conf
    rmdir /etc/systemd/system/ssh.service.d /etc/systemd/system/sshd.service.d 2>/dev/null
    systemctl daemon-reload
else
    if [ -f /etc/redhat-release ]; then
        /sbin/chkconfig csf off
        /sbin/chkconfig lfd off
        /sbin/chkconfig csf --del
        /sbin/chkconfig lfd --del
    elif [ -f /etc/debian_version ] || [ -f /etc/lsb-release ]; then
        update-rc.d -f lfd remove
        update-rc.d -f csf remove
    elif [ -f /etc/gentoo-release ]; then
        rc-update del lfd default
        rc-update del csf default
    elif [ -f /etc/slackware-version ]; then
        rm -vf /etc/rc.d/rc3.d/S80csf
        rm -vf /etc/rc.d/rc4.d/S80csf
        rm -vf /etc/rc.d/rc5.d/S80csf
        rm -vf /etc/rc.d/rc3.d/S85lfd
        rm -vf /etc/rc.d/rc4.d/S85lfd
        rm -vf /etc/rc.d/rc5.d/S85lfd
    else
        /sbin/chkconfig csf off
        /sbin/chkconfig lfd off
        /sbin/chkconfig csf --del
        /sbin/chkconfig lfd --del
    fi
    rm -fv /etc/init.d/csf
    rm -fv /etc/init.d/lfd
fi

rm -fv /etc/chkserv.d/lfd
rm -fv /usr/sbin/csf /usr/sbin/csf-wg
rm -fv /usr/sbin/lfd
rm -fv /etc/cron.d/csf_update
rm -fv /etc/cron.d/lfd-cron
rm -fv /etc/cron.d/csf-cron
rm -fv /etc/logrotate.d/lfd
rm -fv /usr/local/man/man1/csf.man.1

rm -Rfv /etc/csf /usr/local/csf /var/lib/csf

echo
echo "...Done"
